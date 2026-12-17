-- =====================================================================
-- CứuNhanh - schema PostgreSQL 16 + PostGIS (bản thiết kế ban đầu)
-- Chạy TRONG DATABASE (Postgres trên Docker), không phải trong NestJS.
-- Dùng để đối chiếu ERD hôm 17/12. Từ 18/12 bảng thật sẽ do Prisma migration tạo.
-- Tiền/credit lưu bằng bigint (đơn vị VND hoặc credit), không dùng float.
-- =====================================================================

CREATE EXTENSION IF NOT EXISTS postgis;   -- kiểu geography, hàm ST_DWithin
CREATE EXTENSION IF NOT EXISTS citext;    -- (dự phòng) chuỗi không phân biệt hoa thường
-- gen_random_uuid() có sẵn từ Postgres 13, không cần extension

-- ---------------------------------------------------------------------
-- Kiểu enum
-- ---------------------------------------------------------------------
CREATE TYPE user_role           AS ENUM ('customer', 'provider', 'admin');
CREATE TYPE user_status         AS ENUM ('active', 'banned');
CREATE TYPE verification_status AS ENUM ('pending', 'verified', 'rejected');
CREATE TYPE listing_status      AS ENUM ('draft', 'active', 'paused');
CREATE TYPE request_status      AS ENUM ('open', 'matched', 'in_progress', 'done', 'cancelled', 'expired');
CREATE TYPE offer_status        AS ENUM ('pending', 'accepted', 'rejected', 'withdrawn');
CREATE TYPE ledger_type         AS ENUM ('topup', 'unlock_contact', 'refund', 'adjustment');

-- =====================================================================
-- 1. NGƯỜI DÙNG
-- =====================================================================

-- Mọi tài khoản: người mua, thợ, admin. Đăng nhập bằng SĐT + OTP.
CREATE TABLE users (
  id          uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  phone       varchar(15) NOT NULL UNIQUE,                 -- dạng +849xxxxxxxx
  full_name   varchar(100),
  avatar_key  text,                                        -- key file trên MinIO
  role        user_role   NOT NULL DEFAULT 'customer',
  status      user_status NOT NULL DEFAULT 'active',
  created_at  timestamptz NOT NULL DEFAULT now(),
  updated_at  timestamptz NOT NULL DEFAULT now()
);

-- Hồ sơ thợ. users 1-1 provider_profiles (user_id UNIQUE).
CREATE TABLE provider_profiles (
  id                  uuid                PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id             uuid                NOT NULL UNIQUE REFERENCES users(id) ON DELETE RESTRICT,
  display_name        varchar(100)        NOT NULL,
  bio                 text,
  verification_status verification_status NOT NULL DEFAULT 'pending',
  is_on_duty          boolean             NOT NULL DEFAULT false,   -- đang trực, nhận việc gấp
  location            geography(Point, 4326),                       -- vị trí hiện tại (kinh độ, vĩ độ)
  last_seen_at        timestamptz,
  -- CỐ Ý DENORMALIZE: tính từ bảng reviews, để trang tìm kiếm không phải JOIN + AVG.
  -- Đồng bộ: cập nhật trong cùng transaction khi thêm review + job đêm tính lại.
  rating_avg          numeric(3,2)        NOT NULL DEFAULT 0 CHECK (rating_avg BETWEEN 0 AND 5),
  rating_count        integer             NOT NULL DEFAULT 0 CHECK (rating_count >= 0),
  created_at          timestamptz         NOT NULL DEFAULT now(),
  updated_at          timestamptz         NOT NULL DEFAULT now()
);

-- Tìm thợ đang trực quanh vị trí: chỉ index thợ đã duyệt và đang trực (partial GiST index).
CREATE INDEX idx_provider_location_on_duty
  ON provider_profiles USING gist (location)
  WHERE verification_status = 'verified' AND is_on_duty;

-- =====================================================================
-- 2. DỊCH VỤ
-- =====================================================================

-- Cây danh mục: Sửa chữa nhà > Điện nước > Thông tắc (tự tham chiếu parent_id).
CREATE TABLE categories (
  id               uuid         PRIMARY KEY DEFAULT gen_random_uuid(),
  parent_id        uuid         REFERENCES categories(id) ON DELETE RESTRICT,
  name             varchar(100) NOT NULL,
  slug             varchar(100) NOT NULL UNIQUE,            -- sua-khoa, cuu-ho-xe
  attribute_schema jsonb        NOT NULL DEFAULT '{}',      -- thuộc tính riêng: loại xe, loại khoá...
  sort_order       integer      NOT NULL DEFAULT 0,
  is_active        boolean      NOT NULL DEFAULT true,
  CHECK (parent_id IS NULL OR parent_id <> id)
);
CREATE INDEX idx_categories_parent ON categories (parent_id);

-- Dịch vụ thợ đăng bán. provider 1-n listings, category 1-n listings.
CREATE TABLE listings (
  id           uuid           PRIMARY KEY DEFAULT gen_random_uuid(),
  provider_id  uuid           NOT NULL REFERENCES provider_profiles(id) ON DELETE CASCADE,
  category_id  uuid           NOT NULL REFERENCES categories(id) ON DELETE RESTRICT,
  title        varchar(150)   NOT NULL,
  description  text           NOT NULL DEFAULT '',
  price_min    bigint         NOT NULL CHECK (price_min >= 0),
  price_max    bigint         NOT NULL,
  callout_fee  bigint         NOT NULL DEFAULT 0 CHECK (callout_fee >= 0),  -- phí đến tận nơi
  attributes   jsonb          NOT NULL DEFAULT '{}',        -- giá trị theo attribute_schema của danh mục
  status       listing_status NOT NULL DEFAULT 'draft',
  created_at   timestamptz    NOT NULL DEFAULT now(),
  updated_at   timestamptz    NOT NULL DEFAULT now(),
  CHECK (price_max >= price_min)
);
CREATE INDEX idx_listings_provider ON listings (provider_id);
-- Duyệt theo danh mục + phân trang keyset (created_at, id), chỉ listing đang bán.
CREATE INDEX idx_listings_category_active
  ON listings (category_id, created_at DESC, id DESC)
  WHERE status = 'active';

-- Ảnh của listing (tách bảng để đạt 1NF, không lưu danh sách trong 1 ô). listing 1-n images.
CREATE TABLE listing_images (
  id          uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  listing_id  uuid        NOT NULL REFERENCES listings(id) ON DELETE CASCADE,
  object_key  text        NOT NULL,                         -- key trên MinIO/S3
  sort_order  integer     NOT NULL DEFAULT 0,
  created_at  timestamptz NOT NULL DEFAULT now(),
  UNIQUE (listing_id, sort_order)
);

-- Khu vực thợ phục vụ: tâm + bán kính. provider 1-n service_areas.
CREATE TABLE service_areas (
  id          uuid                   PRIMARY KEY DEFAULT gen_random_uuid(),
  provider_id uuid                   NOT NULL REFERENCES provider_profiles(id) ON DELETE CASCADE,
  label       varchar(100)           NOT NULL,              -- "Quận 7", "Thủ Đức"
  center      geography(Point, 4326) NOT NULL,
  radius_m    integer                NOT NULL CHECK (radius_m BETWEEN 500 AND 50000)
);
CREATE INDEX idx_service_areas_provider ON service_areas (provider_id);
CREATE INDEX idx_service_areas_center ON service_areas USING gist (center);

-- =====================================================================
-- 3. YÊU CẦU GẤP
-- =====================================================================

-- Người mua đăng yêu cầu khẩn. user 1-n requests.
CREATE TABLE requests (
  id                uuid                   PRIMARY KEY DEFAULT gen_random_uuid(),
  customer_id       uuid                   NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
  category_id       uuid                   NOT NULL REFERENCES categories(id) ON DELETE RESTRICT,
  title             varchar(150)           NOT NULL,
  description       text                   NOT NULL DEFAULT '',
  location          geography(Point, 4326) NOT NULL,
  address_text      varchar(255),
  search_radius_m   integer                NOT NULL DEFAULT 5000 CHECK (search_radius_m > 0),
  status            request_status         NOT NULL DEFAULT 'open',
  accepted_offer_id uuid,                                    -- FK thêm sau khi có bảng offers
  expires_at        timestamptz            NOT NULL DEFAULT now() + interval '60 minutes',
  created_at        timestamptz            NOT NULL DEFAULT now(),
  updated_at        timestamptz            NOT NULL DEFAULT now()
);
-- Thợ tìm yêu cầu đang mở quanh mình.
CREATE INDEX idx_requests_open_location ON requests USING gist (location) WHERE status = 'open';
-- Lịch sử yêu cầu của một người mua.
CREATE INDEX idx_requests_customer ON requests (customer_id, created_at DESC);
-- Job hết hạn / mở rộng bán kính quét các yêu cầu đang mở.
CREATE INDEX idx_requests_open_expires ON requests (expires_at) WHERE status = 'open';

-- Thợ báo giá cho yêu cầu. request 1-n offers, provider 1-n offers.
CREATE TABLE offers (
  id           uuid         PRIMARY KEY DEFAULT gen_random_uuid(),
  request_id   uuid         NOT NULL REFERENCES requests(id) ON DELETE CASCADE,
  provider_id  uuid         NOT NULL REFERENCES provider_profiles(id) ON DELETE RESTRICT,
  price        bigint       NOT NULL CHECK (price >= 0),
  eta_minutes  integer      NOT NULL CHECK (eta_minutes > 0),     -- bao lâu tới nơi
  message      varchar(500),
  status       offer_status NOT NULL DEFAULT 'pending',
  created_at   timestamptz  NOT NULL DEFAULT now(),
  UNIQUE (request_id, provider_id)                                -- mỗi thợ báo giá 1 lần / yêu cầu
);
CREATE INDEX idx_offers_provider ON offers (provider_id, created_at DESC);
-- Hàng rào cuối cùng chống "2 thợ cùng được nhận": mỗi yêu cầu tối đa 1 offer accepted.
CREATE UNIQUE INDEX uq_offers_one_accepted_per_request
  ON offers (request_id) WHERE status = 'accepted';

-- Vòng tham chiếu requests <-> offers: thêm FK sau khi cả hai bảng đã tồn tại.
ALTER TABLE requests
  ADD CONSTRAINT fk_requests_accepted_offer
  FOREIGN KEY (accepted_offer_id) REFERENCES offers(id) ON DELETE SET NULL;

-- =====================================================================
-- 4. TIỀN (credit)
-- =====================================================================

-- Ví credit, mỗi user một ví. users 1-1 wallets.
CREATE TABLE wallets (
  id          uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id     uuid        NOT NULL UNIQUE REFERENCES users(id) ON DELETE RESTRICT,
  -- CỐ Ý DENORMALIZE: = tổng amount trong ledger_entries của ví.
  -- Đồng bộ: cập nhật trong cùng transaction với dòng ledger; CHECK chặn số dư âm.
  balance     bigint      NOT NULL DEFAULT 0 CHECK (balance >= 0),
  updated_at  timestamptz NOT NULL DEFAULT now()
);

-- Sổ cái: mỗi lần cộng/trừ là 1 dòng, chỉ INSERT, không bao giờ UPDATE/DELETE. wallet 1-n entries.
CREATE TABLE ledger_entries (
  id              uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  wallet_id       uuid        NOT NULL REFERENCES wallets(id) ON DELETE RESTRICT,
  type            ledger_type NOT NULL,
  amount          bigint      NOT NULL CHECK (amount <> 0),   -- dương = cộng, âm = trừ
  balance_after   bigint      NOT NULL CHECK (balance_after >= 0),
  reference_type  varchar(50),                                 -- 'contact_unlock', 'payment'...
  reference_id    uuid,
  idempotency_key varchar(100) UNIQUE,                         -- client retry không bị trừ/cộng 2 lần
  created_at      timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX idx_ledger_wallet_time ON ledger_entries (wallet_id, created_at DESC);

-- Thợ trả credit để xem SĐT người mua của một yêu cầu.
CREATE TABLE contact_unlocks (
  id               uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  provider_id      uuid        NOT NULL REFERENCES provider_profiles(id) ON DELETE RESTRICT,
  request_id       uuid        NOT NULL REFERENCES requests(id) ON DELETE CASCADE,
  ledger_entry_id  uuid        NOT NULL UNIQUE REFERENCES ledger_entries(id) ON DELETE RESTRICT,
  credits_spent    bigint      NOT NULL CHECK (credits_spent > 0),
  created_at       timestamptz NOT NULL DEFAULT now(),
  UNIQUE (provider_id, request_id)                               -- mở khoá lại không bị trừ thêm
);

-- =====================================================================
-- 5. CHAT & ĐÁNH GIÁ
-- =====================================================================

-- Cuộc trò chuyện giữa 1 người mua và 1 thợ (có thể gắn với 1 yêu cầu hoặc 1 listing).
CREATE TABLE conversations (
  id              uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  customer_id     uuid        NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
  provider_id     uuid        NOT NULL REFERENCES provider_profiles(id) ON DELETE RESTRICT,
  request_id      uuid        REFERENCES requests(id) ON DELETE SET NULL,
  listing_id      uuid        REFERENCES listings(id) ON DELETE SET NULL,
  -- CỐ Ý DENORMALIZE: để sort danh sách chat theo tin mới nhất mà không cần MAX(messages).
  last_message_at timestamptz,
  created_at      timestamptz NOT NULL DEFAULT now(),
  -- NULLS NOT DISTINCT (Postgres 15+): coi 2 NULL là bằng nhau, chống tạo trùng cuộc chat.
  UNIQUE NULLS NOT DISTINCT (customer_id, provider_id, request_id, listing_id)
);
CREATE INDEX idx_conversations_customer ON conversations (customer_id, last_message_at DESC);
CREATE INDEX idx_conversations_provider ON conversations (provider_id, last_message_at DESC);

-- Tin nhắn. conversation 1-n messages. id tăng dần để phân trang keyset.
CREATE TABLE messages (
  id               bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  conversation_id  uuid        NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
  sender_id        uuid        NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
  body             text        NOT NULL CHECK (length(body) BETWEEN 1 AND 4000),
  read_at          timestamptz,
  created_at       timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX idx_messages_conversation ON messages (conversation_id, id DESC);

-- Đánh giá thợ sau khi xong việc. Mỗi yêu cầu tối đa 1 review (request 1-1 review).
CREATE TABLE reviews (
  id           uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  request_id   uuid        NOT NULL UNIQUE REFERENCES requests(id) ON DELETE RESTRICT,
  provider_id  uuid        NOT NULL REFERENCES provider_profiles(id) ON DELETE RESTRICT,
  customer_id  uuid        NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
  rating       smallint    NOT NULL CHECK (rating BETWEEN 1 AND 5),
  comment      text,
  created_at   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX idx_reviews_provider ON reviews (provider_id, created_at DESC);
