# Setup Windows và kiểm thử tích hợp — 07/12/2026

Setup mặc định dùng PowerShell/CMD trên Windows và Docker Desktop với Linux containers (backend WSL 2). Không cần thao tác trong distro Linux. [README](../../README.md) chứa hướng dẫn cài đặt và chạy hiện tại.

## Thay đổi

- `lab.ps1` kiểm tra Docker CLI, engine Linux và Compose; ánh xạ ổ Windows sang `/run/desktop/mnt/host/<drive>/...` để Compose trong tools container tìm đúng build context và bind mount. Launcher khôi phục thư mục làm việc và biến môi trường khi kết thúc, truyền lại exit code.
- `lab.cmd` gọi PowerShell với execution policy chỉ áp dụng trong tiến trình launcher.
- README và các hướng dẫn đang dùng chuyển sang lệnh Windows. Nhật ký Linux/WSL cũ được đánh dấu là lịch sử.
- Compile firmware vẫn chạy trong Docker. Nạp ESP32 qua cổng COM dùng Arduino IDE trên Windows; `lab.ps1 firmware flash` dừng với hướng dẫn cụ thể.
- `.gitattributes` giữ LF cho Bash và CRLF cho các launcher Windows.

## Đã kiểm chứng

Thực hiện trực tiếp trong checkout `C:\Users\khanh\Projects\mqtt-lab`, Docker Engine 29.8.0, Compose v5.5.1:

| Kiểm tra | Kết quả |
| --- | --- |
| PowerShell parser, launcher `help`, chặn flash qua COM trong container | PASS; `help` trả 0, flash guard trả 1 |
| `.\lab.cmd init` | PASS; tạo credential giả, ACL runtime, CA và cert broker trên ổ Windows |
| `.\lab.cmd verify` | PASS; mạng internal, broker không publish port, auth hợp lệ, TLS xác thực CA, anonymous/password sai bị từ chối, ACL deny và monitor chỉ đọc |
| `.\lab.cmd dashboard` | PASS; frontend build, broker plaintext/TLS, FastAPI và Nginx chạy; dashboard bind `127.0.0.1:8081` |
| `.\lab.cmd dashboard stop` rồi `.\lab.cmd dashboard` | PASS; stop/start qua launcher Windows, cả hai broker kết nối lại; trạng thái RAM được làm mới sau lần kiểm thử |
| HTTP từ Windows | `/` phục vụ SPA và assets; `/healthz` trả `ok=true`, `brokers.plain=true`, `brokers.tls=true` |
| MQTT → API/SSE | PASS cho cả hai broker; mỗi broker 3 PUBLISH QoS 1 có PUBACK, 3 SSE message và bộ đếm API tăng đúng 3 |
| Phân tách broker và telemetry | PASS; gửi vào một broker không tăng bộ đếm broker kia; nhiệt độ/rung và timing có trong API/SSE |
| Subscriber và capture | PASS; subscriber nhận 3 bản tin plaintext QoS 1; PCAP 50.070 byte |
| `.\lab.cmd analyze WIN-E2E-20261206T171648Z` | PASS; có CONNECT, CONNACK, SUBSCRIBE, SUBACK, PUBLISH và PUBACK |
| Đối chiếu PCAP telemetry | 9 quan sát PUBLISH QoS 1: 3 lượt gửi vào broker và 6 lượt chuyển tiếp tới subscriber/dashboard; các gói `$SYS` được tính riêng trong tổng chỉ mục |
| Python syntax và `git diff --check` | PASS |

Artifact cục bộ (bị Git bỏ qua):

- `data/raw/WIN-E2E-20261206T171648Z/`: `e2e-report.json`, `subscriber.jsonl`, `baseline.pcap`, `packet-index.json` và log broker/capture/subscriber.
- `.runtime/verify-windows.log`, `.runtime/dashboard-windows.log`, `.runtime/dashboard-stop.log`, `.runtime/dashboard-restart.log`, `.runtime/analyze-windows.log`, `.runtime/e2e-windows.log`, `.runtime/pcap-telemetry.tsv`.
- `.runtime/e2e_windows.py`: harness của lần kiểm thử này, dùng Python sẵn có trên máy kiểm thử; Python trên host không phải dependency của launcher lab.

Run ID dùng UTC. Toàn bộ dữ liệu thử đến từ MQTT test client, có `source=software-e2e-test`; đây không phải baseline E00 từ ESP32 vật lý. PCAP và log giữ ở local vì có thể chứa credential lab.

## Phần xác nhận còn lại

- Chưa xác nhận compile ESP32. Build toolchain cài xong Arduino CLI 1.6.0, ESP32 core 4.0.0 và ArduinoMqttClient 0.1.8, nhưng export layer khoảng 9,9 GB bị ngắt khi Docker/WSL khởi động lại (`rpc error ... EOF`). Lần thử lại dùng cache đã được dừng để kết thúc phần chuyển setup Windows. Header Wi-Fi giả dùng thử đã được xóa. Log: `.runtime/firmware-build.log`, `.runtime/firmware-compile.log`.
- Chưa xác minh giao diện bằng trình duyệt: Browser Use báo `The browser access host is unavailable`; Windows Computer Use khôi phục được inventory sau reset nhưng từ chối Chrome với `Computer Use was not approved to use Google Chrome`. Quyền terminal full access không thay thế quyền riêng của công cụ UI.
- Không thấy ESP32 qua USB; COM3/COM4 hiện là Bluetooth. Chưa kiểm chứng upload, Wi-Fi/NTP, Windows Firewall và kết nối từ ESP32 thật. Cần điền `.env.firmware` và làm theo README mục 4.
