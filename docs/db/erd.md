## 1. Người dùng
- users: mọi tài khoản (người mua, thợ, admin), đăng nhập bằng SĐT
- provider_profiles: hồ sơ thợ (tên hiển thị, giới thiệu, trạng thái duyệt, đang trực, vị trí, rating_avg)
- Quan hệ: users 1-1 provider_profiles

## 2. Dịch vụ
- categories: cây danh mục (Sửa chữa nhà > Điện nước > Thông tắc)
- listings: dịch vụ thợ đăng bán (tiêu đề, giá từ–đến, phí đến tận nơi)
- service_areas: khu vực thợ phục vụ (quận/bán kính)
- Quan hệ: provider 1-n listings, category 1-n listings, provider 1-n service_areas

## 3. Yêu cầu gấp
- requests: người mua đăng yêu cầu khẩn (danh mục, vị trí, mô tả, trạng thái)
- offers: thợ báo giá cho một yêu cầu
- contact_unlocks: thợ đã trả credit để xem SĐT người mua
- Quan hệ: user 1-n requests, request 1-n offers, provider 1-n offers

## 4. Tiền
- wallets: ví credit, mỗi user một ví
- ledger_entries: mỗi lần cộng/trừ credit là một dòng, không bao giờ sửa/xoá
- Quan hệ: users 1-1 wallets, wallet 1-n ledger_entries

## 5. Chat & đánh giá
- conversations: cuộc trò chuyện giữa 1 người mua và 1 thợ
- messages: tin nhắn trong cuộc trò chuyện
- reviews: người mua đánh giá thợ sau khi xong việc
- Quan hệ: conversation 1-n messages, provider 1-n reviews, request 1-1 review

![alt text](image.png)