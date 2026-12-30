<!--
This README describes the package. If you publish this package to pub.dev,
this README's contents appear on the landing page for your package.

For information about how to write a good package README, see the guide for
[writing package pages](https://dart.dev/tools/pub/writing-package-pages).

For general information about developing packages, see the Dart guide for
[creating packages](https://dart.dev/guides/libraries/create-packages)
and the Flutter guide for
[developing packages and plugins](https://flutter.dev/to/develop-packages).
-->

TODO: Put a short description of the package here that helps potential users
know whether this package might be useful for them.

## Features

TODO: List what your package can do. Maybe include images, gifs, or videos.

## Getting started

TODO: List prerequisites and provide or point to information on how to
start using the package.

## Usage

```dart
import 'package:core_bloc/core_bloc.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  CoreUiMode.initialized(CoreUi.platform);
  runApp(const MyApp());
}
```

Không gọi `CoreUiMode.initialized` thì mặc định là `CoreUi.platform`.
Cấu hình một lần trước `runApp`:

- `platform`: giữ hiệu ứng UI hiện tại.
- `performance`: bỏ hiệu ứng chạm/kéo và ánh sáng theo điểm chạm ở dialog,
  bottom sheet, snackbar và avatar; không khởi tạo ticker/shader cho hiệu ứng.
  Các thao tác bấm vẫn hoạt động bình thường.
- `thoroughbred`: tạm dùng cùng hiệu ứng với `platform`.
- `liquidGlass`: trên `Scaffold` trả về trực tiếp từ
  `BaseViewState.buildSuccessView()`, chỉ tự bật `extendBodyBehindAppBar` khi dùng
  `WidgetAppbar`, và chỉ tự bật `extendBody` khi dùng `WidgetBottomNavigationBar`.
  Cả hai còn yêu cầu body trực tiếp là thành phần cuộn dọc (`WidgetListView`,
  `ListView`, `GridView`, `SingleChildScrollView`, `CustomScrollView`…). Cuộn ngang
  hoặc body là `SizedBox`, `Column`, `IndexedStack`… không tự bật hai cờ này.
  `WidgetListView` đặt trực tiếp trong body cộng padding top theo app bar.
  Nếu đặt `extendBody: true` thủ công trên Scaffold cha của các tab, padding bottom
  vẫn được truyền xuống Scaffold con qua `IndexedStack`, bao gồm safe area.
  Khi không đặt, Scaffold cha có body `IndexedStack` dùng layout mặc định để chừa
  chỗ cho bottom bar. Cả top và bottom
  chỉ tự cộng khi body của Scaffold đó là `WidgetListView` trực tiếp; bọc list
  qua `SizedBox`, `SafeArea` hoặc widget khác thì tự quản lý padding.
  AppBar/bottom bar mặc định hoặc custom
  không tự bật; các cờ `true` do người dùng đặt trên Scaffold vẫn được giữ.
  Role tùy chỉnh có thể override `extendBodyFor` và `extendBodyBehindAppBarFor`
  để hỗ trợ thêm loại thanh khác, hoặc `canExtendScaffoldBody` để nhận diện thêm
  widget cuộn custom. Padding tự động của `WidgetListView` giữ nguyên; với widget
  cuộn Flutter, dùng padding/sliver và MediaQuery theo API của widget đó.
  `WidgetAppbar` dùng nền
  màu/blur chuyển sắc và bọc `leading` bằng kính tròn có chạm, kéo giãn và nẩy.

## Additional information

### Snackbar theo UI role

`successSnackBar`, `warningSnackBar`, `errorSnackBar`, `coreSnackBar` và
`showPersistentSnackBar` giữ nguyên cách gọi. `LiquidGlassRole` dựng nền bằng
`WidgetLiquidGlass`: màu trạng thái làm tint với opacity 0,65, blur 4 và có
khúc xạ ở mép. Chữ/icon mặc định theo `colorScheme.onSurface` để phù hợp theme;
`OverlaySnackBar(textColor: ...)` vẫn ưu tiên màu được truyền vào.

`PlatformRole` tự dùng giao diện này trên iOS 26+. Các role khác giữ nền snackbar
thông thường; `PerformanceRole` không có hiệu ứng chạm/kéo. Snackbar bình thường
và snackbar chờ vẫn không bật tương tác; snackbar trạng thái giữ hiệu ứng chạm/kéo
nhưng không đóng khi chạm; vuốt xuống để đóng. Snackbar thường hết hạn sau 3 giây khi không
chạm; giữ/kéo sẽ dừng đếm, thả hết ngón tay sẽ bắt đầu lại 3 giây.
snackbar chờ chỉ đóng khi gọi callback trả về.

Role tùy chỉnh có thể override `buildSnackBarSurface` và
`resolveSnackBarTextColor`; với `LiquidGlassRole`, override
`snackBarTintOpacity` để thay độ trong suốt. Overlay không kiểm tra enum mode.

### Pagination

`BaseBloc` tự quản lý vòng đời pagination khi bật `setEnableScrollController`
và gắn `bloc.scrollController` vào `WidgetListView`. Trong handler vẫn gọi
`runNetworkCatching` như các API khác, không cần wrapper hoặc callback kiểm tra
request. `page`, dữ liệu và điều kiện còn trang do BLoC của màn hình quản lý:

```dart
await runNetworkCatching<List<UsersEntity>>(
  onAction: () => repository.listApi(limit, page),
  loadingType: event.isLoad
      ? LoadingNetworkType.normal
      : LoadingNetworkType.none,
  onSuccess: (data) {
    final users = page == 1 ? <UsersEntity>[] : state.listUser.toList();
    users.addAll(data);
    isMoreEnable = data.length >= limit;
    emit(state.copyWith(listUser: users));
  },
);

@override
void onLoadMore() {
  page++;
  add(GetUsersListSampleEvent(false));
  super.onLoadMore();
}

@override
Future<void> onRefresh() {
  page = 1;
  return refreshPage(GetUsersListSampleEvent(false));
}
```

`refreshPage` chờ handler của event refresh kết thúc. Response từ trang cũ
không cập nhật dữ liệu hoặc báo lỗi sau khi refresh đã bắt đầu; API ở loại
event khác vẫn chạy độc lập. Khóa load-more được mở khi handler kết thúc,
kể cả khi network trả lỗi hoặc hết phiên đăng nhập. Cần `await` lời gọi
network trong handler như ví dụ trên.

`enableAutomaticConnectionRecovery: true` dùng chung cho request đầu tiên,
refresh và load-more, kể cả `loadingType: LoadingNetworkType.none`. Khi mất
kết nối (hoặc timeout lúc thiết bị offline), request chờ mạng rồi thử lại;
nếu kết nối vừa bật nhưng request vẫn lỗi mạng, tiếp tục thử với khoảng chờ
1, 2, 4 rồi tối đa 8 giây. Trạng thái `waitingForConnection` giữ xuyên suốt
để snackbar chờ không nhấp nháy. Request đang chờ vẫn giữ khóa load-more.
Lỗi HTTP như 401/500 và timeout ban đầu khi thiết bị vẫn online vẫn đi qua
luồng lỗi thông thường. Cờ recovery chỉ nên bật cho thao tác có thể gọi lại.

### Custom liquid glass

`WidgetLiquidGlass` là shader Flutter riêng, không dùng hiệu ứng native iOS.
Đặt sau ảnh/nội dung nền trong `Stack`; cho widget kích thước hữu hạn:

```dart
Stack(
  children: [
    Positioned.fill(child: Image.asset('assets/background.jpg', fit: BoxFit.cover)),
    Center(
      child: WidgetLiquidGlass(
        borderRadius: BorderRadius.circular(32),
        edgeWidth: 28,
        refraction: 20,
        blur: 3, // 0 = clear glass; larger values soften the backdrop.
        dispersion: 0.008,
        child: const SizedBox(
          width: 280,
          height: 160,
          child: Center(child: Text('Liquid glass')),
        ),
      ),
    ),
  ],
)
```

`edgeWidth` là độ rộng vùng khúc xạ chính tính từ viền vào trong, theo logical
pixel. Giá trị nhỏ tập trung hiệu ứng sát mép; giá trị lớn cho vùng khúc xạ rộng
hơn. Độ dịch tọa độ giảm dần về 0 ở phía trong, với đạo hàm chuyển tiếp
liên tục để nối mềm vào vùng ảnh giữ nguyên.
Bỏ tham số này hoặc truyền `null` để tự chọn 42,5% cạnh ngắn.
`refraction` điều chỉnh cường độ khúc xạ: 0 tương ứng chiết suất 1,
10 tương ứng 1,1 và 20 tương ứng 1,2.
`dispersion` là tán sắc RGB; `tint` chỉnh màu phủ lên kính.
Ví dụ `tint: Color(0x1AD9D9D9)` là màu `#D9D9D9` với opacity khoảng 0,1.
Đặt `tint: Colors.transparent, blur: 0` để có kính trong, không blur.
Shader dựng pháp tuyến của mặt kính cong
từ khoảng cách tới đường viền và tính tia khúc xạ theo định luật Snell.
Nhờ đó ảnh uốn theo cung ở góc bo và có thể đảo chiều sát mép; độ rộng các
phần biến dạng phụ thuộc hình dạng và cường độ khúc xạ.
Chỉ lấy màu tại vị trí đã khúc xạ, không trộn thêm ảnh gốc để tránh nhạt màu
và bóng chữ đôi. Tâm giữ tỉ lệ 1:1. Nền cuộn phía sau được khúc xạ trực tiếp,
không cần điều khiển vị trí của miếng kính.
Chỉ nội dung con được clip theo hình kính; nguồn backdrop giữ vùng xung quanh.
Ngoài hình kính, shader giữ nguyên nền. Phản chiếu sáng ở giữa mép trên/dưới,
viền đen phía ngoài toàn bộ hình kính. `lightRimIntensity` chỉnh phản chiếu trắng,
`darkRimIntensity` chỉnh viền đen độc lập; cả hai mặc định 0,07 và nhận giá trị 0–1.
Viền đen dày khoảng 0,5 logical pixel ở hai bên, giảm mượt còn 0,125 ở trên/dưới,
hiển thị ở cả light/dark mode và không phủ vào phần kính bên trong.
Vùng sáng trên/dưới kéo dài theo cung viền, với lõi trắng mảnh khoảng 0,85
logical pixel, không nhuộm theo màu tint. Viền dùng vùng chống răng cưa theo
pixel màn hình (có tính scale khi kéo) thay vì làm mềm một logical pixel,
để giữ nét ở DPR cao. Hai thông số viền điều khiển cường độ theo đường đáp ứng
thị giác; đặt từng thông số về 0 để tắt riêng viền tương ứng,
vẫn giữ nguyên khúc xạ và tint.
Shader nội suy bilinear để làm mượt mép ảnh.
Ảnh/nội dung phía sau phải do Flutter vẽ; nội dung con của kính được vẽ sau
bộ lọc nên giữ nét. Trên Impeller, shader không cần ticker hay chụp nền thành ảnh.
Dùng ở kích thước hữu hạn, không xoay/nghiêng lớp kính.

Khúc xạ chạy trên cả Impeller và Skia, tự chọn theo backend. Impeller lọc trực
tiếp nền sống; Skia chạy cùng shader trên ảnh cắt của phần nội dung Flutter phía
sau kính, lấy lại mỗi frame nên tốn thêm GPU. Platform view native có thể không
có trong ảnh này. `blur` điều chỉnh Gaussian blur nền trước khi khúc xạ,
theo logical pixel; không làm mờ icon/nội dung con hay nền ngoài miếng kính.
`blur: 0` giữ ảnh rõ. Với nút nhỏ có thể bắt đầu ở `blur: 2` đến `4`.
Chỉ có một tham số `blur`, mặc định là 2, dùng chung cho Impeller và Skia. `blur: 20` làm mờ nền; `blur: 0` chọn kính rõ.
`PerformanceRole` kế thừa `ThoroughbredRole`, giữ giao diện/kính tĩnh nhưng
override `enableTouchFeedback: false` để bỏ ánh sáng chạm, phóng khi giữ,
kéo giãn và nẩy. Các widget đọc cờ này từ `roleUi`, không kiểm tra mode trực tiếp.
`WidgetLiquidGlass` tự dùng `TouchReactiveSurface`: ánh sáng theo điểm chạm,
kéo giãn theo hướng kéo và nẩy lò xo khi thả. So với cấu hình trước, vùng chạm
sáng thêm 20%, ánh sáng sát mép nhẹ hơn và mảnh còn 0,65 logical pixel.
Chạm giữ liquid phóng toàn bộ widget lên 1,1 lần, kể cả khi chưa rê tay.
Liquid dùng độ nhạy kéo 1,8 và mức giãn thêm khi rê tay tối đa 0,24;
dialog/bottom sheet dùng cùng `TouchReactiveSurface` như giao diện classic:
`pressedScale: 1.015`, `maxStretch: 0.035`, `bounceOnRelease: false`.
Độ nhạy kéo của dialog là 1, của bottom sheet là 0,25; thời gian phản hồi
giữ mặc định. Lớp kính bên trong tắt tương tác riêng, chỉ thay phần hiển thị.
Giảm chuyển động của hệ thống tắt kéo/nẩy.

`coreDialog` và `coreBottomSheet` chọn giao diện qua `roleUi.dialogType` và
`roleUi.bottomSheetType`. `LiquidGlassRole` dùng kính khúc xạ, tint opacity
0,65 và `blur: 4`; màu tint lấy từ `DialogTheme`/`BottomSheetTheme` khi có.
`ThoroughbredRole` dùng panel classic có tương tác, `PerformanceRole` dùng
classic và tắt tương tác. `PlatformRole` tự chọn liquid cho iOS 26 trở lên,
classic cho các nền tảng còn lại. Có thể override hai getter này trong role
riêng mà không cần thay các lệnh gọi mở dialog/bottom sheet.

```dart
CoreUiMode.initialized(CoreUi.liquidGlass);

await coreDialog(title: 'Thông báo', body: const Text('Nội dung'));
await coreBottomSheet(title: 'Tùy chọn', body: const Text('Nội dung'));
```

Nguồn nền khúc xạ và viền ngoài
đi cùng hình kính khi kéo; mode `performance` bỏ cả ánh sáng và kéo giãn.
Widget này dùng độc lập hoặc được `WidgetAppbar` dùng tự động cho `leading` ở
mode `liquidGlass`: back, menu drawer hoặc widget do bạn truyền vào. Icon và
callback của `leading` giữ nguyên, chỉ thêm lớp kính tròn và tương tác.
Leading có bóng mềm theo hình kính: lệch xuống 4 logical pixel, blur radius 14.
Bóng đi theo thao tác kéo/giãn và Hero; chỉ vẽ ngoài silhouette để không ám
tối tâm kính. `WidgetLiquidGlass` dùng riêng có thể nhận `shadows: [BoxShadow(...)]`;
mặc định danh sách này rỗng. Bóng không tạo thêm BackdropFilter.
Nút back vẫn dùng `Navigator.maybePop`. `automaticallyImplyLeading: false`
vẫn tắt leading tự động; `leading` đã là `WidgetLiquidGlass` không bị bọc lần hai.
Nền AppBar của liquid dùng màu `backgroundColor` hoặc màu AppBar từ theme.
Opacity tăng mềm từ 0 ở đáy lên 0,4 ở trên, bao gồm vùng status bar.
Bán kính blur tăng từ 0 lên Gaussian sigma 6 logical pixel trong 60% chiều cao
tính từ đáy; 40% phía trên giữ blur tối đa. Opacity màu vẫn chuyển trên toàn
bộ chiều cao AppBar.
Cấu hình hiện tại của `_LiquidAppBarBackground` trong
`lib/widget/widget_appbar.dart` là sigma 6 và tỷ lệ chuyển tiếp 60/40.
Các tham số nằm trong phần nội bộ này; `LiquidGlassRole` chọn kiểu giao diện,
không có constructor `appBarSigma` / `appBarBlurStrength`.

Vùng nền kéo xuống thêm 24 logical pixel, không thay đổi chiều cao toolbar
hay padding nội dung. Gaussian lọc dọc trước, ngang sau để mọi mẫu ngang dùng
cùng bán kính tại hàng đó; tránh trộn các bán kính khác nhau trong vùng chuyển.
Một lượt kết thúc ở độ phân giải màn hình nối 3 pixel logical cuối (khi bán
kính blur đã gần 0) với nền gốc, tránh đường nối do hạ/nâng độ phân giải.
Tọa độ phóng lại bù phần inset một texel của snapshot Impeller theo DPR,
để mép ảnh không dịch sang phải. Lấy mẫu bilinear theo tâm texel; các lượt
sau bỏ vùng đệm trong suốt khỏi tổng trọng số và kéo dài pixel hợp lệ ở mép
viewport, tránh quầng đen trên nền sáng.
Hai lượt Gaussian xử lý nền trực tiếp trên GPU, không hòa ảnh gốc
với một lớp blur cố định. Native matrix filter hạ về độ phân giải logical pixel
trước khi lọc rồi nội suy lên lại, giảm tải trên màn hình mật độ cao (chi tiết
nhỏ hơn một logical pixel có thể mềm hơn sát đáy). Filter và shader được tái
sử dụng khi cuộn. Vùng lấy mẫu chỉ bao quanh AppBar, gồm biên đệm cho kernel;
title/icon vẫn sắc nét và leading vẫn kéo được ra ngoài toolbar.
`PlatformRole` trên iOS 26+ dùng cùng nền này. Trên Skia, hai lượt Gaussian chạy
trên ảnh cắt của phần trang phía sau AppBar, lấy lại mỗi frame.

Kiểu app bar (`WidgetAppbarType.classic` hoặc `WidgetAppbarType.liquidGlass`)
luôn lấy từ `roleUi.appBarType`; `WidgetAppbar` không nhận tham số `type`.
Role chỉ chọn kiểu và quyền tương tác; leading, nền blur và
Hero được dựng trong `lib/widget/widget_appbar.dart`.

Khi chuyển màn hình, `WidgetAppbar` dựng một lớp kính
chung cho Hero và chỉ cross-fade icon bên trong. Kính vẫn khúc xạ nền trực tiếp;
flight không tạo ticker/shader ánh sáng chạm. `PlatformRole` trên iOS 26+ dùng
cùng cách dựng này. Filter chỉ xử lý vùng quanh kính (có chừa đủ vùng lấy mẫu
và blur), thay vì vùng nền toàn màn hình. Native filter được tái sử dụng khi
hình học/thông số không đổi; shader cập nhật lại khi kéo giãn hay di chuyển.
`enableTouchFeedback: false` có thể dùng cho các bản kính chỉ để hiển thị.

Phần tính khúc xạ và phản chiếu được điều chỉnh từ
[liquid_glass_easy của Ahmed Gamil](https://github.com/AhmeedGamil/liquid_glass_easy).
Chỉ tích hợp phần hiển thị; không thêm dependency, controller di chuyển,
metaball hay hiệu ứng hút/gộp kính. Xem `THIRD_PARTY_NOTICES.md` và giấy phép MIT
đi kèm trong `third_party/`.

Demo nền lưới từ gốc app:

```sh
flutter run -t core_bloc/example/liquid_glass_demo.dart
```

TODO: Tell users more about the package: where to find more information, how to
contribute to the package, how to file issues, what response they can expect
from the package authors, and more.

### Bottom navigation liquid glass

`WidgetBottomNavigationBar` dùng như `BottomNavigationBar` của Flutter và tự
chọn kiểu theo `roleUi.bottomNavigationBarType`. Ba tham số sau chỉ áp dụng cho
kiểu `liquidGlass`:

| Tham số | Mặc định | Tác dụng |
| --- | --- | --- |
| `glassColor` | màu surface hơi tối, opacity 0,6 (light); xám nhạt (dark) | màu phủ lên thanh kính |
| `backgroundBlur` | 1 | độ mờ của nội dung phía sau thanh |
| `highlightBlur` | 0 | độ mờ sau highlight khi nghỉ; trong lại khi chạm |

```dart
WidgetBottomNavigationBar(
  currentIndex: index,
  onTap: onChanged,
  backgroundBlur: 0,
  highlightBlur: 4,
  items: items,
)
```

`backgroundColor` chỉ dùng cho kiểu classic. Phần hiển thị và chuyển động giống
package `flutter_liquid_glass_navigation`; khi sửa một bên, cập nhật bên còn lại.

### Chi phí GPU của liquid glass

Liquid glass phải xử lý lại nền khi nội dung phía sau thay đổi. Cache shader
và native filter tránh cấp phát lặp lại; chúng không biến khúc xạ/blur thành
ảnh tĩnh miễn phí khi cuộn. Nhiều lớp kính chồng lên nhau, vùng lọc lớn, sigma
cao và màn hình mật độ cao đều tăng chi phí. Thoroughbred không có các lượt
lọc nền này nên nhẹ hơn.

Sampler của các shader liquid dùng nội suy bilinear phần cứng qua
`FragmentShader.setImageSampler(..., filterQuality: FilterQuality.low)`.
Một ảnh trong suốt 1×1 dùng chung chỉ thiết lập sampling: engine thay sampler
đầu tiên bằng nền sống khi thực thi `ImageFilter.shader`. Đây không phải ảnh
chụp màn hình; không có readback hoặc ticker bổ sung. Cơ chế đã đối chiếu trên
Flutter 3.47.1; khi nâng engine cần kiểm tra lại việc bảo toàn sampler descriptor.
Gaussian AppBar gộp hai tap liền nhau khi vị trí nằm đúng tâm texel; vị trí lẻ
vẫn giữ cách tính từng tap để không dịch ảnh.

Highlight bottom navigation tính vùng đệm theo độ thu ảnh, độ uốn và bán kính
blur thực tế, thay cho vùng 70px của mô hình khúc xạ cũ. Vùng lấy mẫu vẫn đủ
cho tia khúc xạ; các hằng số hình ảnh, viền, sigma và tương tác không bị giảm.
Highlight ở trạng thái nghỉ chỉ tạo backdrop filter khi `highlightBlur` lớn hơn 0. Khúc xạ vẫn liên tục
khi cuộn, không thay bằng ảnh nền tĩnh hoặc tắt khi đang chạm.

Các thay đổi này giảm công việc dư thừa, không bảo đảm một nhiệt độ hay FPS
cố định trên mọi thiết bị. So sánh bản Release trên cùng màn hình/nội dung;
việc thiết bị nóng hơn còn phụ thuộc thời gian tải GPU và nhiệt độ ban đầu.
