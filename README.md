# Dự án minh họa Microservices với Spring Boot và Spring Cloud trên Kubernetes — KubePay


## Tổng quan
Dự án minh họa một hệ thống tài chính đơn giản, cho phép người dùng:
- Đăng ký
- Đăng nhập
- Nạp tiền vào ví
- Chuyển tiền cho người dùng khác



## Công nghệ và mô hình kiến trúc
- Java 17+
- Spring Boot 3.2.0, Spring Cloud 2023.0.0
- WireMock, JUnit, kiểm thử tích hợp
- Kubernetes, Docker
- Kiến trúc Microservices, Value Object, DDD, DDT
- Logbook, Micrometer, tài liệu Swagger/OpenAPI


## Kiến trúc

Dự án áp dụng kiến trúc microservices, đóng gói và triển khai trên Kubernetes (k8s). Các dịch vụ chính — Gateway, Auth, User và Wallet — giao tiếp với nhau để cung cấp các chức năng của hệ thống.

Sơ đồ dưới đây minh họa kiến trúc của dự án:

```mermaid
graph TD

gateway[<b>Dịch vụ Gateway</b><br/>gateway:8100, path=/**]
auth[<b>Dịch vụ Auth</b><br/>auth:8101]
user[<b>Dịch vụ User</b><br/>user:8102]
wallet[<b>Dịch vụ Wallet</b><br/>wallet:8103]
gateway --> |/auth/**| auth
gateway --> |/user/**| user
gateway --> |/wallet/**| wallet
auth --> |createUser, getUserInfo| user
wallet --> |getUserInfo| user
wallet --> |getServiceToken| auth
wallet -.-> |<b>Dịch vụ bên ngoài</b><br/>path=/billing/**<br/>Giới hạn tốc độ<br/><br/>performTopUp| gateway
user --> |createWallet| wallet
user --> |getServiceToken| auth

style gateway fill:#e2e2e2,stroke:#333,stroke-width:2px
style auth fill:#e2e2e2,stroke:#333,stroke-width:2px
style user fill:#e2e2e2,stroke:#333,stroke-width:2px
style wallet fill:#e2e2e2,stroke:#333,stroke-width:2px
```

## Cấu trúc dự án
Dự án Java Spring sử dụng Maven và được chia thành nhiều module:

- **root**
  - gateway *(Cổng truy cập công khai cho người dùng; tiếp nhận yêu cầu API, chuyển tiếp đến các dịch vụ và phục vụ tệp tĩnh.)*
  - common *(Chứa các chức năng dùng chung giữa những dịch vụ.)*
  - auth *(Xử lý xác thực và phân quyền.)*
  - user *(Xử lý các nghiệp vụ liên quan đến người dùng.)*
  - wallet *(Xử lý ví và các giao dịch tiền.)*

## Các khái niệm

### Cấu trúc module dịch vụ

Mỗi module dịch vụ được chia thành các module con nhằm phân tách rõ trách nhiệm và chức năng.

**Module Auth**
- **auth-sdk**: SDK tích hợp chức năng xác thực vào các module hoặc dịch vụ khác.
- **auth-api**: Chứa các giao diện và định nghĩa API xác thực.
- **auth-client**: Feign client thực hiện các lời gọi từ xa liên quan đến xác thực.
- **auth-service**: Phần triển khai chính các nghiệp vụ xác thực, chạy dưới dạng ứng dụng Spring.

**Module User**
- **user-api**: Chứa các giao diện và định nghĩa API liên quan đến người dùng.
- **user-client**: Feign client thực hiện các lời gọi từ xa liên quan đến người dùng.
- **user-service**: Phần triển khai chính các nghiệp vụ người dùng như lấy thông tin và tạo tài khoản.

**Module Wallet**
- **wallet-api**: Chứa các giao diện và định nghĩa API cho ví và giao dịch tài chính.
- **wallet-client**: Feign client thực hiện các lời gọi từ xa liên quan đến ví.
- **wallet-service**: Phần triển khai chính các nghiệp vụ ví như tạo ví, nạp tiền và chuyển tiền.

Mỗi module có phiên bản riêng, được quản lý bằng biến Maven. Cách này giúp đồng bộ phiên bản giữa các module và không cần cập nhật thủ công thư viện ở nhiều nơi trong dự án.

### Xử lý lỗi


Để mang lại trải nghiệm nhất quán và hỗ trợ gỡ lỗi, mọi lỗi từ các dịch vụ đều được trả về theo một định dạng chuẩn. Bất kể lỗi phát sinh từ dịch vụ nào, client (trình duyệt web, ứng dụng JavaScript, v.v.) đều nhận được phản hồi theo cấu trúc sau:

```json
{
  "message": "Nội dung mô tả lỗi",
  "type": "ERROR_TYPE_HERE"
}
```

Ví dụ, phản hồi lỗi khi không tìm thấy ví sẽ có dạng:

```json
{
  "message": "Không tìm thấy ví của người nhận",
  "type": "WALLET_NOT_FOUND"
}
```

### Tài liệu Swagger / OpenAPI / OAS 3.0

Tài liệu API của dự án sử dụng OpenAPI Specification (OAS) 3.0 và cung cấp giao diện tương tác để khám phá các endpoint của dịch vụ. Chọn dịch vụ ở góc trên bên phải. Vì lý do bảo mật, mặc định chỉ hiển thị đặc tả của `@PublicApiController`. Thông tin Git và quá trình build cũng được cung cấp để tham khảo.

![Screencast](gateway/gateway-service/src/main/resources/static/swagger.png)

Để xem tài liệu, truy cập `/swagger-ui` trên bất kỳ dịch vụ nào, ví dụ: http://localhost:8100/swagger-ui.

## Biên dịch và chạy dự án

Dự án được tổ chức thành nhiều module Spring. Trước khi bắt đầu, hãy cài đặt Java 17 trở lên trên máy tính [theo hướng dẫn này](https://www.java.com/en/download/help/download_options.html).

### Cài đặt thư viện

Dự án có tích hợp Maven Wrapper để sử dụng đúng phiên bản Maven mà không cần cài đặt riêng. Để cài đặt thư viện, chạy:

```bash
./mvnw clean install -DskipTests
```

Lệnh này sử dụng Maven Wrapper. Nếu phiên bản Maven cần thiết chưa có trên máy, script sẽ tự tải về, sau đó làm sạch dự án và cài đặt các thư viện. Cách này giúp môi trường thiết lập nhất quán.

### Chạy trên máy cục bộ

1. Mở thư mục gốc của dự án.

2. Chạy lệnh sau để khởi động các dịch vụ:

```bash
./bin/run-all.sh
```

Sau khi các dịch vụ khởi động, mở http://localhost:8100 bằng trình duyệt.

Ngoài ra, bạn có thể khởi động từng dịch vụ thủ công bằng Maven Wrapper. Ví dụ, để chạy dịch vụ gateway:

```bash
cd ./gateway/gateway-service
./../../mvnw spring-boot:run
```

Hoặc

```bash
java -jar ./gateway/gateway-service/target/*.jar
```

Các module dịch vụ có thể chạy:

- `gateway/gateway-service`
- `auth/auth-service`
- `user/user-service`
- `wallet/wallet-service`

### Sử dụng Docker Compose

Dự án có Dockerfile cho từng module. Trước tiên, hãy build các Docker image:

```bash
./mvnw clean install -DskipTests
docker build -t kubepay.gateway:latest ./gateway/gateway-service
docker build -t kubepay.auth:latest ./auth/auth-service
docker build -t kubepay.user:latest ./user/user-service
docker build -t kubepay.wallet:latest ./wallet/wallet-service
```

Sau khi build image, dùng Docker Compose để điều phối các container. Hãy đảm bảo bạn đang ở thư mục chứa các tệp `docker-compose.yml` và `.env`:

```bash
docker-compose up
```

Sau khi các dịch vụ khởi động, mở http://localhost:8100 bằng trình duyệt.

### Sử dụng Kubernetes trên Docker Desktop (Windows PowerShell)

Cách thiết lập này dùng Docker để build image dịch vụ và cụm Kubernetes tích hợp trong Docker Desktop để chạy chúng. Không cần Minikube.

Điều kiện cần:

- Docker Desktop đã được cài đặt và đang chạy; bật **Kubernetes** trong phần Settings.
- Có thể chạy `kubectl` trong PowerShell. Docker Desktop thường tự cấu hình context `docker-desktop`.
- Java 17 trở lên.

Tại thư mục gốc của dự án, xác nhận Kubernetes đang hoạt động và được chọn:

```powershell
kubectl config use-context docker-desktop
kubectl cluster-info
```

Build các thành phần ứng dụng và Docker image. Cụm Kubernetes trên Docker Desktop có thể sử dụng các image được build cục bộ:

```powershell
.\mvnw.cmd clean install -DskipTests
docker build -t kubepay.gateway:latest .\gateway\gateway-service
docker build -t kubepay.auth:latest .\auth\auth-service
docker build -t kubepay.user:latest .\user\user-service
docker build -t kubepay.wallet:latest .\wallet\wallet-service
```

Triển khai ConfigMap và bốn dịch vụ:

```powershell
kubectl apply -f .\k8s\configmap.yml
kubectl apply -f .\k8s\gateway-service.yml
kubectl apply -f .\k8s\auth-service.yml
kubectl apply -f .\k8s\user-service.yml
kubectl apply -f .\k8s\wallet-service.yml
kubectl get pods,services
kubectl wait --for=condition=Ready pod -l app=gateway --timeout=180s
```

Chuyển tiếp cổng của dịch vụ gateway trong một cửa sổ PowerShell riêng. Giữ cửa sổ đó mở trong khi sử dụng ứng dụng:

```powershell
kubectl port-forward service/gateway 8100:80
```

Mở **http://localhost:8100**. Swagger UI khả dụng tại http://localhost:8100/swagger-ui.

Để kiểm tra dịch vụ gặp lỗi, dùng `kubectl get pods`, `kubectl describe pod <pod-name>` và `kubectl logs deployment/<service-name>`. Để dừng và gỡ bỏ bản demo:

```powershell
kubectl delete -f .\k8s\wallet-service.yml
kubectl delete -f .\k8s\user-service.yml
kubectl delete -f .\k8s\auth-service.yml
kubectl delete -f .\k8s\gateway-service.yml
kubectl delete -f .\k8s\configmap.yml
```
