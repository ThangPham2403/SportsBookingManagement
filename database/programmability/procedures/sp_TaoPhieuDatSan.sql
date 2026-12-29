SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;   -- bắt buộc ON vì bảng có chỉ mục duy nhất kèm WHERE
GO


/* sp_TaoPhieuDatSan: đặt sân, chống trùng lịch khi nhiều người đặt cùng lúc (UC13).

   Ý TƯỞNG CHỐNG TRÙNG
   Nếu chỉ "kiểm tra rồi thêm", hai phiên có thể cùng kiểm tra, cùng thấy trống và
   cùng thêm. Ở đây mỗi phiên phải KHÓA DÒNG CỦA SÂN trước khi kiểm tra. Phiên đến
   sau chờ phiên trước COMMIT, rồi mới kiểm tra và lúc đó thấy sân đã có người đặt.
   Chỉ khóa một dòng SAN nên khách đặt sân khác không phải chờ.

   @DichVu là chuỗi JSON, ví dụ N'[{"MaDichVu":"DV001","SoLuong":2}]'

   Ví dụ:
     DECLARE @Ma VARCHAR(10);
     EXEC dbo.sp_TaoPhieuDatSan @MaKhachHang = 'KH001', @MaSan = 'SN001', @NgaySuDung = '2027-01-15',
          @GioBatDau = '17:00', @GioKetThuc = '19:00', @MaPhieuDatSan = @Ma OUTPUT;
     SELECT @Ma; */
CREATE PROCEDURE dbo.sp_TaoPhieuDatSan
    @MaKhachHang   VARCHAR(10),
    @MaSan         VARCHAR(10),
    @NgaySuDung    DATE,
    @GioBatDau     TIME(0),
    @GioKetThuc    TIME(0),
    @DichVu        NVARCHAR(MAX) = NULL,
    @MaCode        VARCHAR(30)   = NULL,      -- mã khuyến mãi khách nhập
    @GhiChu        NVARCHAR(500) = NULL,
    @MaPhieuDatSan VARCHAR(10)   OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;        -- gặp lỗi là hủy cả giao dịch, không để dữ liệu dở dang

    DECLARE @BayGio    DATETIME2(0) = SYSDATETIME();
    -- Ghép ngày với giờ để so được với thời điểm hiện tại và lịch bảo trì
    DECLARE @LucBatDau  DATETIME2(0) = CAST(@NgaySuDung AS DATETIME) + CAST(@GioBatDau  AS DATETIME);
    DECLARE @LucKetThuc DATETIME2(0) = CAST(@NgaySuDung AS DATETIME) + CAST(@GioKetThuc AS DATETIME);
    DECLARE @MaTaiKhoan VARCHAR(10), @TrangThaiSan NVARCHAR(20), @TrangThaiCoSo NVARCHAR(20);
    DECLARE @DonGia DECIMAL(18,2), @TienSan DECIMAL(18,2), @TongTien DECIMAL(18,2), @TienGiam DECIMAL(18,2);
    DECLARE @DsDichVu TABLE (MaDichVu VARCHAR(10), SoLuong INT, DonGia DECIMAL(18,2));   -- dịch vụ khách chọn
    DECLARE @MaKhuyenMai VARCHAR(10), @LoaiGiam NVARCHAR(20), @MucGiam DECIMAL(18,2),
            @DonToiThieu DECIMAL(18,2), @SoLuongToiDa INT, @SoLuotDaDung INT;

    SET @MaPhieuDatSan = NULL;

    BEGIN TRY
        ---------------- 1. Kiểm tra dữ liệu vào (chưa cần khóa gì) ----------------
        SELECT @MaTaiKhoan = kh.MaTaiKhoan
        FROM dbo.KHACHHANG kh
        JOIN dbo.TAIKHOAN tk ON tk.MaTaiKhoan = kh.MaTaiKhoan
        WHERE kh.MaKhachHang = @MaKhachHang AND tk.TrangThai = N'HOAT_DONG';

        IF @MaTaiKhoan IS NULL
            THROW 50001, N'Khách hàng không tồn tại hoặc tài khoản đã bị khóa.', 1;
        IF @GioBatDau >= @GioKetThuc
            THROW 50002, N'Giờ bắt đầu phải nhỏ hơn giờ kết thúc.', 1;               -- BR05
        IF @LucBatDau < @BayGio
            THROW 50003, N'Không được đặt sân trong quá khứ.', 1;                    -- BR08

        -- Báo cho trigger nhật ký biết ai đang thao tác
        EXEC sp_set_session_context N'MaTaiKhoan', @MaTaiKhoan;

        BEGIN TRANSACTION;

        ---------------- 2. KHÓA DÒNG SÂN ----------------
        -- UPDLOCK: khóa cập nhật, hai phiên không thể cùng giữ trên một dòng.
        -- Khóa được giữ đến COMMIT/ROLLBACK. Đây là dòng quyết định của cả procedure.
        SELECT @TrangThaiSan = TrangThai
        FROM dbo.SAN WITH (UPDLOCK)
        WHERE MaSan = @MaSan;

        SELECT @TrangThaiCoSo = cs.TrangThai
        FROM dbo.SAN s
        JOIN dbo.KHUVUC kv      ON kv.MaKhuVuc = s.MaKhuVuc
        JOIN dbo.COSOTHETHAO cs ON cs.MaCoSo = kv.MaCoSo
        WHERE s.MaSan = @MaSan;

        IF @TrangThaiSan IS NULL
            THROW 50004, N'Sân không tồn tại.', 1;
        IF @TrangThaiSan <> N'HOAT_DONG' OR @TrangThaiCoSo <> N'HOAT_DONG'
            THROW 50005, N'Sân hoặc cơ sở đang không hoạt động.', 1;                 -- BR04, BR07

        ---------------- 3. Kiểm tra trùng lịch, SAU khi đã khóa ----------------
        -- Hai khoảng giờ giao nhau khi: bắt đầu trước lúc kia kết thúc VÀ kết thúc
        -- sau lúc kia bắt đầu. 17-19 và 19-21 chỉ chạm nhau nên vẫn đặt được.
        -- FORCESEEK: đi thẳng tới đúng sân và ngày này qua chỉ mục, không quét cả bảng.
        -- Quét cả bảng sẽ đụng dòng mà khách đặt SÂN KHÁC đang ghi dở, dễ gây deadlock.
        IF EXISTS (SELECT 1
                   FROM dbo.CHITIETDATSAN WITH (FORCESEEK (UX_CTDS_San_Ngay_GioBatDau (MaSan, NgaySuDung)))
                   WHERE MaSan = @MaSan
                     AND NgaySuDung = @NgaySuDung
                     AND TrangThai <> N'DA_HUY'
                     AND GioBatDau  < @GioKetThuc
                     AND GioKetThuc > @GioBatDau)
            THROW 50006, N'Sân đã có người đặt trong khung giờ này.', 1;             -- BR06

        IF EXISTS (SELECT 1 FROM dbo.BAOTRISAN
                   WHERE MaSan = @MaSan
                     AND TrangThai IN (N'DU_KIEN', N'DANG_THUC_HIEN')
                     AND ThoiGianBatDau  < @LucKetThuc
                     AND ThoiGianKetThuc > @LucBatDau)
            THROW 50007, N'Sân có lịch bảo trì trong khung giờ này.', 1;             -- BR07

        ---------------- 4. Lấy giá đang có hiệu lực ----------------
        SET @DonGia = dbo.fn_LayGiaSan(@MaSan, @NgaySuDung, @GioBatDau, @GioKetThuc, @BayGio);  -- BR09
        IF @DonGia IS NULL
            THROW 50008, N'Không có giá cho giờ này: ngoài giờ mở cửa, vắt qua hai khung giờ, hoặc chưa có bảng giá.', 1;

        ---------------- 5. Tính tiền sân và tiền dịch vụ ----------------
        -- Giá theo giờ nên tiền sân = đơn giá x số phút / 60. Nhân trước chia sau, vì
        -- 90 / 60 là chia hai số nguyên, kết quả bị làm tròn xuống còn 1.
        SET @TienSan = @DonGia * DATEDIFF(MINUTE, @GioBatDau, @GioKetThuc) / 60;

        IF @DichVu IS NOT NULL
        BEGIN
            -- OPENJSON biến chuỗi JSON thành bảng hai cột MaDichVu, SoLuong
            INSERT INTO @DsDichVu (MaDichVu, SoLuong, DonGia)
            SELECT dv.MaDichVu, j.SoLuong, dv.DonGia
            FROM OPENJSON(@DichVu) WITH (MaDichVu VARCHAR(10), SoLuong INT) j
            JOIN dbo.DICHVU dv ON dv.MaDichVu = j.MaDichVu AND dv.TrangThai = N'HOAT_DONG';

            -- Số dòng tìm được ít hơn số dòng gửi lên: có dịch vụ sai mã hoặc ngừng bán
            IF @@ROWCOUNT <> (SELECT COUNT(*) FROM OPENJSON(@DichVu))
                THROW 50009, N'Có dịch vụ không tồn tại hoặc đã ngừng bán.', 1;
        END;

        SELECT @TongTien = @TienSan + ISNULL(SUM(SoLuong * DonGia), 0) FROM @DsDichVu;

        ---------------- 6. Khuyến mãi (nếu có), mỗi phiếu một mã (BR15) ----------------
        IF @MaCode IS NOT NULL
        BEGIN
            -- Khóa dòng khuyến mãi để hai khách không cùng dùng lượt cuối cùng.
            -- Mọi phiên đều khóa theo một thứ tự SAN -> KHUYENMAI nên không chờ vòng tròn.
            SELECT @MaKhuyenMai = MaKhuyenMai, @LoaiGiam = LoaiGiamGia, @MucGiam = MucGiamGia,
                   @DonToiThieu = GiaTriDonToiThieu, @SoLuongToiDa = SoLuongToiDa
            FROM dbo.KHUYENMAI WITH (UPDLOCK)
            WHERE MaCode = @MaCode
              AND TrangThai = N'HOAT_DONG'
              AND CAST(@BayGio AS DATE) BETWEEN NgayBatDau AND NgayKetThuc;

            IF @MaKhuyenMai IS NULL
                THROW 50010, N'Mã khuyến mãi không tồn tại hoặc không còn hiệu lực.', 1;   -- BR13
            IF @TongTien < @DonToiThieu
                THROW 50011, N'Đơn chưa đạt giá trị tối thiểu để dùng mã khuyến mãi.', 1;  -- BR13

            -- Đếm lượt đã dùng; phiếu đã hủy thì trả lại lượt
            SELECT @SoLuotDaDung = COUNT(*)
            FROM dbo.APDUNGKHUYENMAI ad
            JOIN dbo.PHIEUDATSAN p ON p.MaPhieuDatSan = ad.MaPhieuDatSan
            WHERE ad.MaKhuyenMai = @MaKhuyenMai AND p.TrangThai <> N'DA_HUY';

            -- SoLuongToiDa NULL (không giới hạn) thì phép so sánh không đúng, bỏ qua lỗi này
            IF @SoLuotDaDung >= @SoLuongToiDa
                THROW 50012, N'Mã khuyến mãi đã hết lượt sử dụng.', 1;

            SET @TienGiam = CASE WHEN @LoaiGiam = N'PHAN_TRAM' THEN @TongTien * @MucGiam / 100
                                 WHEN @MucGiam > @TongTien     THEN @TongTien   -- không giảm quá tổng đơn
                                 ELSE @MucGiam END;
        END;

        ---------------- 7. Mọi kiểm tra đã qua: GHI DỮ LIỆU ----------------
        -- Lấy mã trước (cùng công thức với DEFAULT của bảng) để dùng cho các bảng con
        SET @MaPhieuDatSan = 'PD' + FORMAT(NEXT VALUE FOR dbo.SEQ_PHIEUDATSAN, '000');

        INSERT INTO dbo.PHIEUDATSAN (MaPhieuDatSan, MaKhachHang, NgayTao, GhiChu)
        VALUES (@MaPhieuDatSan, @MaKhachHang, @BayGio, @GhiChu);

        -- Ghi lại đơn giá lúc đặt (BR10): bảng giá đổi sau này không ảnh hưởng phiếu cũ
        INSERT INTO dbo.CHITIETDATSAN (MaPhieuDatSan, MaSan, NgaySuDung, GioBatDau, GioKetThuc,
                                       DonGiaApDung, ThanhTien)
        VALUES (@MaPhieuDatSan, @MaSan, @NgaySuDung, @GioBatDau, @GioKetThuc, @DonGia, @TienSan);

        INSERT INTO dbo.CHITIETDICHVU (MaPhieuDatSan, MaDichVu, SoLuong, DonGiaApDung, ThanhTien)
        SELECT @MaPhieuDatSan, MaDichVu, SoLuong, DonGia, SoLuong * DonGia
        FROM @DsDichVu;                                 -- không chọn dịch vụ thì bảng rỗng, thêm 0 dòng

        IF @MaKhuyenMai IS NOT NULL
            INSERT INTO dbo.APDUNGKHUYENMAI (MaPhieuDatSan, MaKhuyenMai, SoTienGiam)
            VALUES (@MaPhieuDatSan, @MaKhuyenMai, @TienGiam);

        COMMIT TRANSACTION;       -- lưu tất cả và nhả khóa, phiên đang chờ được chạy tiếp
        EXEC sp_set_session_context N'MaTaiKhoan', NULL;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;      -- còn giao dịch đang mở thì hủy hết
        SET @MaPhieuDatSan = NULL;
        EXEC sp_set_session_context N'MaTaiKhoan', NULL;
        THROW;                                          -- ném lại đúng lỗi gốc cho backend
    END CATCH
END;
GO


-- Test 1: đặt sân thành công (ngày đặt phải sau hôm nay)
BEGIN TRAN;      -- ROLLBACK ở cuối trả dữ liệu về như cũ
EXEC dbo.sp_TaoPhieuDatSan @MaKhachHang = 'KH001', @MaSan = 'SN001', @NgaySuDung = '2027-06-15',
     @GioBatDau = '17:00', @GioKetThuc = '19:00', @MaPhieuDatSan = NULL;
SELECT * FROM dbo.CHITIETDATSAN WHERE MaSan = 'SN001' AND NgaySuDung = '2027-06-15';
ROLLBACK;

-- Test 2: bị chặn, người thứ hai đặt 18:00-20:00 giao giờ với người thứ nhất, lỗi 50006
-- (không cần ROLLBACK vì procedure gặp lỗi đã tự ROLLBACK)
BEGIN TRAN;
EXEC dbo.sp_TaoPhieuDatSan @MaKhachHang = 'KH001', @MaSan = 'SN001', @NgaySuDung = '2027-06-15',
     @GioBatDau = '17:00', @GioKetThuc = '19:00', @MaPhieuDatSan = NULL;
EXEC dbo.sp_TaoPhieuDatSan @MaKhachHang = 'KH002', @MaSan = 'SN001', @NgaySuDung = '2027-06-15',
     @GioBatDau = '18:00', @GioKetThuc = '20:00', @MaPhieuDatSan = NULL;
