## 1 Tao module

- Khởi tạo khung Clean Architecture cho module mới bằng lệnh `make module <ten_module>` (hoặc `dart run core_bloc/lib/generator/generate_module.dart <ten_module>`).

---

## 2 Trien khai API cho module

### Thông tin bắt buộc phải có
Trước khi viết code, kiểm tra người dùng đã cung cấp đủ các thông tin sau chưa:
1. **Module / Feature** cần triển khai (nếu chưa có thì tạo theo mục 1).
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
