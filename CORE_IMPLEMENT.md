## 1 Tạo Network Module (`lib/module/network_module.dart`)

Quy chuẩn tạo `NetworkModule` sử dụng `NetworkService` và `NetworkAuthConfig` của `core_bloc`.
- Mặc định luôn lưu và đọc token bảo mật bằng `Storage.setStringSecure` / `Storage.getStringSecure` (dùng hằng key trong `lib/res/my_k.dart`, ví dụ `MyK.kAccessToken`, `MyK.kRefreshToken`; nếu chưa có thì bổ sung vào `MyK`).
- Mặc định luôn có `onAuthenticationError` hiển thị `coreDialog` (`canPop: false`) thông báo hết phiên đăng nhập và nút "Đăng xuất".

#### Trường hợp A: Chỉ cung cấp `baseUrl` (không có refresh token endpoint)
- **Thông tin bắt buộc**: `baseUrl`.
- **Cách triển khai**:
  - Khởi tạo `NetworkService(baseUrl: ..., networkAuthConfig: NetworkAuthConfig(...))`.
  - Chỉ cấu hình `accessToken` (đọc từ `Storage.getStringSecure(MyK.kAccessToken)`) và `onAuthenticationError`.
  - **Không** cấu hình `endpoint`, `refreshToken`, `buildRequestBody`, `onRefreshSuccess` (khi gặp lỗi 401 sẽ không tự refresh mà kích hoạt thẳng `onAuthenticationError`).

```dart
class NetworkModule {
  NetworkModule._();

  static final NetworkService instance = NetworkService(
    baseUrl: "https://quanlytuyendung.atin.vn",
    networkAuthConfig: NetworkAuthConfig(
      accessToken: () async => Storage.getStringSecure(MyK.kAccessToken),
      onAuthenticationError: () {
        coreDialog(
          canPop: false,
          title: "Thông báo",
          body: const Text("Phiên đăng nhập đã hết hạn, đăng xuất tài khoản"),
          actions: [
            ButtonAction(
              title: "Đăng xuất",
              onTap: () {
                // Xóa token & điều hướng về màn đăng nhập
                pushNamedAndRemoveAll(AppRouter.login);
              },
            ),
          ],
        );
      },
    ),
  );
}
```

#### Trường hợp B: Có cung cấp `baseUrl` và `refresh` endpoint
- **Thông tin bắt buộc**:
  1. `baseUrl`.
  2. **Refresh endpoint**: nếu người dùng đưa full URL trùng `baseUrl` thì tách lấy phần path (vd: `https://quanlytuyendung.atin.vn/auth/refresh` → `"/auth/refresh"`).
  3. **Request body của API refresh** (`buildRequestBody`): key chứa refresh token (vd: `"refreshToken": refresh`) và các field đi kèm nếu có.
  4. **Response keys của API refresh** (`onRefreshSuccess`): tên key trả về cho access token (vd: `accessToken` / `access_token`) và refresh token (vd: `refreshToken` / `refresh_token`), kể cả trường hợp lồng trong `response['data']`.
- **Quy tắc hỏi lại**: Nếu người dùng có đưa `refresh` endpoint nhưng thiếu **request body** hoặc **tên key response** để lấy token, **dừng lại và hỏi ngược lại** trước khi viết code, không tự đoán.
- **Cách triển khai**:
  - Cấu hình đủ `endpoint`, `accessToken`, `refreshToken`, `buildRequestBody`, `onRefreshSuccess`, `onAuthenticationError`.
  - Trong `onRefreshSuccess`, lấy đúng theo key response người dùng cung cấp (`response['accessToken']` hoặc `response['access_token']`...) và lưu bằng `Storage.setStringSecure` khi chuỗi không rỗng.

```dart
class NetworkModule {
  NetworkModule._();

  static final NetworkService instance = NetworkService(
    baseUrl: "https://quanlytuyendung.atin.vn",
    networkAuthConfig: NetworkAuthConfig(
      endpoint: "/auth/refresh",
      refreshToken: () async => Storage.getStringSecure(MyK.kRefreshToken),
      accessToken: () async => Storage.getStringSecure(MyK.kAccessToken),
      buildRequestBody: (refresh) => {
        "refreshToken": refresh,
      },
      onRefreshSuccess: (response) async {
        final accessToken = response['accessToken']?.toString() ?? "";
        final refreshToken = response['refreshToken']?.toString() ?? "";
        if (accessToken.isNotEmpty) {
          await Storage.setStringSecure(MyK.kAccessToken, accessToken);
        }
        if (refreshToken.isNotEmpty) {
          await Storage.setStringSecure(MyK.kRefreshToken, refreshToken);
        }
      },
      onAuthenticationError: () {
        coreDialog(
          canPop: false,
          title: "Thông báo",
          body: const Text("Phiên đăng nhập đã hết hạn, đăng xuất tài khoản"),
          actions: [
            ButtonAction(
              title: "Đăng xuất",
              onTap: () {
                // Xóa token & điều hướng về màn đăng nhập
                pushNamedAndRemoveAll(AppRouter.login);
              },
            ),
          ],
        );
      },
    ),
  );
}
```

**Ví dụ prompt mẫu (Mục 1):**
- *Chỉ có `baseUrl`:*
  > "Tham khảo `CORE_IMPLEMENT.md` mục 1, tạo module network với baseUrl `https://quanlytuyendung.atin.vn`."
- *Có thêm `refresh` endpoint:*
  > "Tham khảo `CORE_IMPLEMENT.md` mục 1, tạo module network với baseUrl `https://quanlytuyendung.atin.vn`, refresh endpoint `https://quanlytuyendung.atin.vn/auth/refresh`, request body `{ \"refreshToken\": refresh }`, response trả về `access_token` và `refresh_token`."

---

## 2 Triển khai API cho module

### Thông tin bắt buộc phải có
Trước khi viết code, kiểm tra người dùng đã cung cấp đủ các thông tin sau chưa:
1. **Module / Feature** cần triển khai (nếu chưa có thì tạo bằng lệnh `make module <ten_module>`).
2. **Method API**: `get`, `post`, `put`, `patch` hoặc `delete`.
3. **URL / Endpoint API**: nếu là full URL trùng `baseUrl` trong `NetworkModule.instance` thì tách lấy phần path `endpoint` (vd: `https://quanlytuyendung.atin.vn/api/token/auth` → `"/api/token/auth"`).
4. **Có dùng token hay không (`withToken`)**: `true` hoặc `false`.
5. **Request**: các tham số đầu vào của hàm và payload gửi đi (`query` cho `get`/`delete`, `data` cho `post`/`put`/`patch`/`delete`).
6. **Response & Model / Entity**: cấu trúc JSON response để tạo `Model<Ten>`, và danh sách các field cần map sang `<Ten>Entity`.

> **Quy tắc hỏi lại:** Nếu thiếu **bất kỳ** thông tin nào trong 6 mục trên (vd: thiếu JSON response để tạo model, chưa rõ `withToken = true/false`, chưa rõ field nào đưa vào entity...), **dừng lại và hỏi ngược lại người nhập lệnh** trước khi code, không tự đoán.

---

### Quy trình triển khai chuẩn (theo mẫu `lib/feature/login`)

1. **Model & Entity**
   - Tạo `lib/feature/<module>/data/model/model_<ten>.dart` với `fromJson` / `toJson` từ JSON response.
   - Gắn `@entityField` lên các field cần xuất ra Entity.
   - Chạy `make entity lib/feature/<module>/data/model/model_<ten>.dart` để tự sinh `lib/feature/<module>/domain/entities/<ten>_entity.dart` và các extension `.toEntity()`.
2. **Remote Datasource (`lib/feature/<module>/data/datasource/<module>_remote.dart`)**
   - Dùng `final NetworkService _service = NetworkModule.instance;`.
   - Gọi `_service.<method>(endpoint: ..., data: ... / query: ..., withToken: ..., fromJson: (json) => Model<Ten>.fromJson(json))` trả về `Future<Result<Model<Ten>>>`.
3. **Domain Repository (`lib/feature/<module>/domain/repositories/<module>_repository.dart`)**
   - Khai báo method trong `abstract interface class <Module>Repository` trả về `Future<Result<<Ten>Entity>>`.
4. **Repository Impl (`lib/feature/<module>/data/repositories/<module>_repository_impl.dart`)**
   - Implement method trong `@LazySingleton(as: <Module>Repository) class <Module>RepositoryImpl` bằng cách gọi `await _remote.<tenHam>(...).toEntity()`.
5. **Kiểm tra**
   - Chạy `flutter analyze` (và `make build` nếu có thêm/sửa DI hoặc Freezed).

---

### Ví dụ mẫu (tham chiếu `feature/login`)

- **`model_login.dart`**:
```dart
class ModelLogin {
  @entityField
  String? accessToken;
  @entityField
  String? expires;
  @entityField
  String? refreshToken;
  // ... các field khác từ response + fromJson/toJson + extension sinh bởi make entity
}
```

- **`login_remote.dart`**:
```dart
@lazySingleton
class LoginRemote {
  final NetworkService _service = NetworkModule.instance;

  Future<Result<ModelLogin>> loginApi(String username, String password) {
    return _service.post(
      endpoint: "/api/token/auth",
      data: {
        "username": username,
        "password": password,
        "client_id": "IAC_Cloud",
        "client_secret": "1a82f1d60ba6353bb64a8fb4b05e4bc4",
        "grant_type": "password",
      },
      withToken: false,
      fromJson: (json) => ModelLogin.fromJson(json),
    );
  }
}
```

- **`login_repository.dart`**:
```dart
abstract interface class LoginRepository {
  Future<Result<LoginEntity>> loginApi(String username, String password);
}
```

- **`login_repository_impl.dart`**:
```dart
@LazySingleton(as: LoginRepository)
class LoginRepositoryImpl implements LoginRepository {
  final LoginRemote _remote;

  const LoginRepositoryImpl(this._remote);

  @override
  Future<Result<LoginEntity>> loginApi(String username, String password) async {
    return await _remote
        .loginApi(username, password)
        .toEntity();
  }
}
```

### Ví dụ prompt mẫu (Mục 2)
> "Tham khảo `CORE_IMPLEMENT.md` mục 2, triển khai API cho module `login` (chưa cần gọi trong bloc):
> - Method: `POST`
> - URL: `https://quanlytuyendung.atin.vn/api/token/auth`
> - Token: `withToken = false`
> - Model: `ModelLogin`
> - Entity fields: `accessToken`, `expires`, `refreshToken`
> - Request body:
> ```json
> {
>   "username": username,
>   "password": password,
>   "client_id": "IAC_Cloud",
>   "client_secret": "1a82f1d60ba6353bb64a8fb4b05e4bc4",
>   "grant_type": "password"
> }
> ```
> - Response JSON: `{ ... }`"

---

## 3 Triển khai API có phân trang (Load More & Pull-to-Refresh)

### Thông tin bắt buộc phải có
Trước khi viết code, kiểm tra người dùng đã cung cấp đủ:
1. Toàn bộ **6 thông tin bắt buộc của Mục 2** (Module, Method, URL/Endpoint, `withToken`, Request, Response & Model/Entity).
2. **Tham số phân trang**: tên query/body cho số trang & kích thước trang (vd: `page` & `itemsPerPage`, `page` & `limit`, hoặc `offset` / `cursor`), giá trị bắt đầu (`page = 1` hay `0`) và `limit` mặc định.
3. **Điều kiện dừng phân trang (`isMoreEnable`)**: response có trả metadata tổng số bản ghi/trang không (vd: `totalRows`, `total`, `hasMore`...) hay so sánh `items.length >= limit`.

> **Quy tắc hỏi lại:** Nếu thiếu **bất kỳ** thông tin nào ở trên (vd: chưa rõ tên tham số phân trang, chưa rõ response trả list trực tiếp hay bọc trong `{ data, totalRows }`, chưa rõ `withToken`...), **dừng lại và hỏi ngược lại người nhập lệnh** trước khi code, không tự đoán.

---

### Quy trình triển khai chuẩn (dựa theo `Pagination` của `core_bloc` & mẫu `ListSample`)

1. **Data & Domain (theo Mục 2)**
   - Triển khai `Model`, `Entity` (`make entity`), `Remote`, `Repository`, `RepositoryImpl` với tham số phân trang (vd: `int page, int limit`).
   - Nếu response có metadata phân trang (vd: `totalRows` + `data`), đưa cả 2 vào Entity bọc ngoài (vd: `RecommendedEntity(totalRows, data)`).
2. **State (`lib/feature/<module>/presentation/<module>_state.dart`)**
   - Thêm `@Default([]) List<<Item>Entity> <tenList>` (và `@Default(0) int total<Ten>` nếu có `totalRows`).
   - Chạy `make state <module>` (hoặc `make build`) để sinh lại `*.freezed.dart`.
3. **Event (`lib/feature/<module>/presentation/<module>_event.dart`)**
   - Khai báo event tải danh sách kèm cờ loading: `const Get<Ten><Module>Event([this.isLoading = true])` với `final bool isLoading;`.
4. **BLoC (`lib/feature/<module>/presentation/<module>_bloc.dart`)**
   - Khai báo `final int _limit = 20;` (theo API) và `int _page = 1;`.
   - Trong `onInitBloc()`: bật `setEnableScrollController = true;` và gọi event tải trang đầu trong `WidgetsBinding.instance.addPostFrameCallback` (kiểm tra `if (isClosed) return;`).
   - Trong handler: gọi `runNetworkCatching` (import `package:core_bloc/common/network_catching.dart`). `BaseBloc` đã tự động bọc vòng đời phân trang (`runPaginationEvent` & `trackPaginationEvent`), nên tự khóa chống gọi trùng `isLoadMore` và bỏ qua lượt cũ về muộn khi refresh.
     - `loadingType: event.isLoading ? LoadingNetworkType.normal : LoadingNetworkType.none` (lần đầu hiện loading chung, load more / refresh để `none`).
     - Trong `onSuccess`:
       - Nếu `_page == 1` thì tạo list mới, ngược lại copy `state.<tenList>.toList()` rồi `addAll(items)`.
       - Cập nhật `isMoreEnable`: ưu tiên metadata API (vd: `isMoreEnable = listState.length < totalRows;`), nếu không có metadata thì dùng `isMoreEnable = items.length >= _limit;`.
       - `emit(state.copyWith(...))`.
   - Override `onLoadMore()`: tăng `_page++`, gọi `add(const Get<Ten><Module>Event(false))`, rồi gọi `super.onLoadMore()`.
   - Override `onRefresh()`: đặt lại `_page = 1` và `return refreshPage(const Get<Ten><Module>Event(false));` để `WidgetListView` đợi `Future` hoàn tất rồi mới tắt refresh indicator.
   - Nếu có tìm kiếm / bộ lọc: reset `_page = 1` trước khi gọi lại API với `isLoading: true`.
5. **View (`lib/feature/<module>/presentation/<module>_view.dart`)**
   - Trong `buildSuccessView()`, dùng `WidgetListView.builder` (hoặc `.separated`) nối trực tiếp:
     - `controller: bloc.scrollController`
     - `onRefresh: bloc.onRefresh`
     - `itemCount: state.<tenList>.length`
   - **Không** tự gắn `ScrollController` listener và **không** tự chèn loading footer trong `itemBuilder`, vì `WidgetListView` tự hiển thị `WidgetWait` ở cuối danh sách khi danh sách có item và `isMoreEnable == true`.
6. **Kiểm tra**
   - Chạy `make state <module>` (hoặc `make build`) và `flutter analyze`.

---

### Ví dụ mẫu (BLoC & View)

- **`list_sample_state.dart`**:
```dart
@freezed
abstract class ListSampleState with _$ListSampleState {
  const factory ListSampleState({
    @Default([]) List<UsersEntity> listUser,
  }) = _ListSampleState;
}
```

- **`list_sample_event.dart`**:
```dart
final class GetUsersListSampleEvent extends ListSampleEvent {
  const GetUsersListSampleEvent([this.isLoading = true]);

  final bool isLoading;
}
```

- **`list_sample_bloc.dart`**:
```dart
final int _limit = 20;
int _page = 1;

@override
void onInitBloc() {
  setEnableScrollController = true;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (isClosed) return;
    add(const GetUsersListSampleEvent());
  });
  super.onInitBloc();
}

Future<void> _onGetListUser(
  GetUsersListSampleEvent event,
  Emitter<ListSampleState> emit,
) async {
  await runNetworkCatching<List<UsersEntity>>(
    onAction: () => _repository.listApi(_limit, _page),
    loadingType: event.isLoading
        ? LoadingNetworkType.normal
        : LoadingNetworkType.none,
    onSuccess: (data) {
      final users = _page == 1 ? <UsersEntity>[] : state.listUser.toList();
      users.addAll(data);
      // Nếu API có totalRows: isMoreEnable = users.length < totalRows;
      isMoreEnable = data.length >= _limit;
      emit(state.copyWith(listUser: users));
    },
  );
}

@override
void onLoadMore() {
  _page++;
  add(const GetUsersListSampleEvent(false));
  super.onLoadMore();
}

@override
Future<void> onRefresh() {
  _page = 1;
  return refreshPage(const GetUsersListSampleEvent(false));
}
```

- **`list_sample_view.dart`**:
```dart
WidgetListView.builder(
  controller: bloc.scrollController,
  onRefresh: bloc.onRefresh,
  itemCount: state.listUser.length,
  itemBuilder: (_, index) {
    final user = state.listUser[index];
    return ListTile(title: Text(user.lastName ?? 'Không có thông tin'));
  },
)
```

---

### Ví dụ prompt mẫu (Mục 3)
> "Tham khảo `CORE_IMPLEMENT.md` mục 3, triển khai API phân trang cho module `work`:
> - Method: `GET`
> - URL: `https://quanlytuyendung.atin.vn/api/job-postings/recommended`
> - Token: `withToken = true`
> - Query phân trang: `page` (bắt đầu từ 1), `itemsPerPage` (mặc định 10)
> - Model: `ModelRecommended`
> - Entity: `RecommendedEntity` gồm `totalRows` và `data` (`id`, `title`, `enterpriseName`, `salaryMin`, `salaryMax`)
> - Dừng load more khi `list.length >= totalRows`
> - Response JSON: `{ "data": [...], "totalRows": 45 }`
> - Nối luôn vào `WorkBloc` (load lần đầu, load more, pull-to-refresh) và `WidgetListView.builder` ở `WorkView`."
