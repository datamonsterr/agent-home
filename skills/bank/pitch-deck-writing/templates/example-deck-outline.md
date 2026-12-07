# Dàn ý Deck (Mẫu tổng hợp) — Tự động hóa xử lý tranh chấp đơn hàng

- **Nguồn được phép dùng:** Tài liệu chính sách xử lý tranh chấp mẫu v1.0, log mẫu 1.000 ca Q4 (dữ liệu tổng hợp).
- **Ngân sách slide chính:** 8 slide (≤ 10); toàn bộ bằng chứng, bảng tính và giả định đặt ở phụ lục click-only (`A1`–`A4`).

## Slide chính

| # | Tiêu đề (câu hỏi ngắn) | Dòng kết luận | Nội dung (hiển thị gì, số nào) | Appendix |
|---|---|---|---|---|
| 1 | Mục tiêu của sáng kiến này là gì? | Giảm 40% lượt Ops xử lý thủ công cho nhóm tranh chấp Medium có đủ dữ liệu đối chiếu, vẫn giữ tỷ lệ khiếu nại lại ≤ baseline. | 1 câu Outcome + điều kiện đi tiếp / dừng sau Pilot (không nêu ngày hay tên người giao). | A1 |
| 2 | Quy trình hôm nay gãy ở đâu? | 7 bước kiểm tra thủ công khiến thời gian đóng ca trung bình mất 18 phút, trong khi 62% ca có thể trả lời ngay từ log giao nhận. | 1 sơ đồ luồng hiện tại kèm 3 điểm nghẽn gắn đúng bước xảy ra. | A2 |
| 3 | Ba vai trò đang gặp khó gì? | Khách chờ lâu, Đối tác giao hàng thiếu thông tin giải trình, Ops lặp lại thao tác tra cứu giống nhau. | 3 job story ngắn (Khách · Đối tác · Ops), không lặp số liệu từ slide 2. | — |
| 4 | Vì sao chọn 3 UC Medium, không phải High? | Chọn UC có thể chứng minh bằng dữ liệu hệ thống; các ca High liên quan an toàn/tài chính lớn luôn cần người quyết. | Trả lời trực tiếp 3 câu hỏi chính của owner (Có / Không / Có điều kiện + lý do). | A3 |
| 5 | Nguyên tắc thiết kế cốt lõi là gì? | Hệ thống chỉ tự đóng ca khi bằng chứng cứng trùng khớp 100%; mọi vùng xám chuyển Ops kèm thẻ tóm tắt. | 4 nguyên tắc, mỗi nguyên tắc gắn 1 số dữ liệu hoặc nhãn "owner chốt". | A3 |
| 6 | Giải pháp mới vận hành thế nào? | Một luồng thống nhất: thu thập ngữ cảnh → đối chiếu dữ liệu → trả kết quả hoặc chuyển Ops với thẻ tóm tắt. | 1 sơ đồ luồng đơn giản theo làn hệ thống (User App · Partner App · Triage Agent · Rule Engine · Admin Portal). | A4 |
| 7 | Luồng mới chạy trên từng UC ra sao? | Một khung duy nhất, chỉ thay bộ quy tắc đối chiếu cho 3 UC: giao thiếu món, giao sai địa chỉ, chậm vượt ngưỡng. | Khung tương tác chọn UC bên trái + so sánh Today vs New bên phải (dữ liệu minh họa tổng hợp). | A4 |
| 8 | Kế hoạch pilot và quyết định cần chốt? | Chạy P1 Shadow run trước để đo độ khớp, đạt ngưỡng mới mở P2 Pilot tự động đóng ca. | 2 thẻ giai đoạn (P1 Shadow run, P2 Pilot) + 3 quyết định cần owner chốt. | A1 |

## Phụ lục (click-only)

| Mã | Gọi từ | Loại | Định dạng | Nội dung + nguồn |
|---|---|---|---|---|
| A1 | Slide 1 ("tiết kiệm 40%"), Slide 8 ("ngưỡng P1") | Reasoning | Công thức + bảng đầu vào | Cách ước lượng công tiết kiệm trên 100 ca và ngưỡng đi tiếp/dừng (dữ liệu tổng hợp). |
| A2 | Slide 2 ("7 bước") | Evidence | Bộ màn hình minh họa có chú thích | Chuỗi thao tác hiện tại trên Admin Portal (nguồn: tài liệu vận hành mẫu). |
| A3 | Slide 4 ("3 UC Medium"), Slide 5 ("bằng chứng cứng") | Data | Bảng phân loại UC | Bảng phân bố 1.000 ca mẫu theo mức độ nghiêm trọng và khả năng kiểm chứng bằng dữ liệu. |
| A4 | Slide 6 ("Rule Engine"), Slide 7 ("3 UC") | Reasoning | Decision table | Bảng điều kiện đầu vào → kết luận (Tự đóng / Chuyển Ops) cho từng UC. |
