SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;   -- bắt buộc ON vì bảng có chỉ mục duy nhất kèm WHERE
GO

/* sp_XacNhanThanhToan: ghi nhận một lần khách trả tiền (UC16, BR12).
   Một phiếu có thể trả nhiều lần (đặt cọc rồi trả nốt), nhưng tổng không vượt số phải trả.
   @MaNhanVien để NULL khi khách tự thanh toán trực tuyến, @MaGiaoDich để NULL khi trả tiền mặt.
   Ví dụ:
     DECLARE @Ma VARCHAR(10);
     EXEC dbo.sp_XacNhanThanhToan @MaPhieuDatSan = 'PD001', @MaPhuongThuc = 'PT001',
          @SoTien = 100000, @MaNhanVien = 'NV001', @MaThanhToan = @Ma OUTPUT; */
CREATE PROCEDURE dbo.sp_XacNhanThanhToan
    @MaPhieuDatSan VARCHAR(10),
    @MaPhuongThuc  VARCHAR(10),
    @SoTien        DECIMAL(18,2),
    @MaNhanVien    VARCHAR(10) = NULL,
    @MaGiaoDich    VARCHAR(50) = NULL,
    @MaThanhToan   VARCHAR(10) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @TrangThai NVARCHAR(20), @DaTra DECIMAL(18,2), @ConLai DECIMAL(18,2);
    SET @MaThanhToan = NULL;

    BEGIN TRY
        IF @SoTien IS NULL OR @SoTien <= 0
            THROW 50031, N'Số tiền thanh toán phải lớn hơn 0.', 1;
        IF NOT EXISTS (SELECT 1 FROM dbo.PHUONGTHUCTHANHTOAN
                       WHERE MaPhuongThuc = @MaPhuongThuc AND TrangThai = N'HOAT_DONG')
            THROW 50032, N'Phương thức thanh toán không hợp lệ.', 1;

        BEGIN TRANSACTION;

        -- Khóa phiếu: hai thu ngân cùng thu một phiếu thì người sau phải chờ, rồi đọc
        -- được số còn lại mới. Không khóa thì cả hai cùng thấy "còn 200.000" và thu hai lần.
        SELECT @TrangThai = TrangThai
        FROM dbo.PHIEUDATSAN WITH (UPDLOCK)
        WHERE MaPhieuDatSan = @MaPhieuDatSan;

        IF @TrangThai IS NULL
            THROW 50033, N'Phiếu đặt sân không tồn tại.', 1;
        IF @TrangThai = N'DA_HUY'
            THROW 50034, N'Phiếu đã hủy, không thể thanh toán.', 1;

        SELECT @DaTra = ISNULL(SUM(SoTien), 0)
        FROM dbo.THANHTOAN
        WHERE MaPhieuDatSan = @MaPhieuDatSan AND TrangThai = N'THANH_CONG';

        SET @ConLai = dbo.fn_TongTienPhieu(@MaPhieuDatSan) - @DaTra;
        IF @SoTien > @ConLai
            THROW 50035, N'Số tiền vượt quá số còn phải thanh toán.', 1;                   -- BR12

        -- @MaGiaoDich NULL thì phép = không đúng với dòng nào nên tiền mặt không bị chặn.
        -- Chỉ mục UX_THANHTOAN_MaGiaoDich là lớp chặn cuối nếu hai phiên gửi cùng mã.
        IF EXISTS (SELECT 1 FROM dbo.THANHTOAN WHERE MaGiaoDich = @MaGiaoDich)
            THROW 50036, N'Mã giao dịch đã được ghi nhận.', 1;

        SET @MaThanhToan = 'TT' + FORMAT(NEXT VALUE FOR dbo.SEQ_THANHTOAN, '000');

        INSERT INTO dbo.THANHTOAN (MaThanhToan, MaPhieuDatSan, MaPhuongThuc, SoTien,
                                   TrangThai, MaNhanVien, MaGiaoDich)
        VALUES (@MaThanhToan, @MaPhieuDatSan, @MaPhuongThuc, @SoTien,
                N'THANH_CONG', @MaNhanVien, @MaGiaoDich);

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @MaThanhToan = NULL;
        THROW;
    END CATCH
END;
GO


-- Test 1: khách trả 50.000đ, có thêm một dòng THANH_CONG
BEGIN TRAN;      -- ROLLBACK ở cuối trả dữ liệu về như cũ
EXEC dbo.sp_XacNhanThanhToan @MaPhieuDatSan = 'PD120', @MaPhuongThuc = 'PT001', @SoTien = 50000, @MaThanhToan = NULL;
SELECT * FROM dbo.THANHTOAN WHERE MaPhieuDatSan = 'PD120';
ROLLBACK;

-- Test 2: bị chặn, trả nhiều hơn số còn nợ, lỗi 50035
EXEC dbo.sp_XacNhanThanhToan @MaPhieuDatSan = 'PD120', @MaPhuongThuc = 'PT001', @SoTien = 99000000, @MaThanhToan = NULL;
