SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;   -- bắt buộc ON vì bảng có chỉ mục duy nhất kèm WHERE
GO

/* sp_CapNhatTrangThaiSan: đổi trạng thái sân: HOAT_DONG, BAO_TRI, NGUNG_HOAT_DONG (UC10, UC19).
   Không cho đóng sân khi còn khách sắp chơi, phải hủy hoặc chuyển lịch cho khách trước:
   - BAO_TRI        : chỉ xét lượt đặt trong hôm nay, vì bảo trì là tạm thời;
   - NGUNG_HOAT_DONG: xét mọi lượt đặt từ bây giờ trở đi.
   Ví dụ: EXEC dbo.sp_CapNhatTrangThaiSan @MaSan = 'SN001', @TrangThaiMoi = N'BAO_TRI'; */
CREATE PROCEDURE dbo.sp_CapNhatTrangThaiSan
    @MaSan        VARCHAR(10),
    @TrangThaiMoi NVARCHAR(20)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @TrangThaiCu NVARCHAR(20), @BayGio DATETIME = GETDATE(), @DenNgay DATE;

    BEGIN TRY
        IF @TrangThaiMoi IS NULL OR @TrangThaiMoi NOT IN (N'HOAT_DONG', N'BAO_TRI', N'NGUNG_HOAT_DONG')
            THROW 50041, N'Trạng thái sân không hợp lệ.', 1;

        -- Xét lượt đặt đến ngày nào: bảo trì thì hết hôm nay, ngừng hẳn thì không giới hạn
        SET @DenNgay = CASE WHEN @TrangThaiMoi = N'BAO_TRI' THEN CAST(@BayGio AS DATE) ELSE '9999-12-31' END;

        BEGIN TRANSACTION;

        -- Khóa dòng SAN giống sp_TaoPhieuDatSan. Nhờ vậy không có khách nào đặt chen vào
        -- giữa lúc kiểm tra "không còn lượt đặt" và lúc đổi trạng thái.
        SELECT @TrangThaiCu = TrangThai
        FROM dbo.SAN WITH (UPDLOCK)
        WHERE MaSan = @MaSan;

        IF @TrangThaiCu IS NULL
            THROW 50042, N'Sân không tồn tại.', 1;

        IF @TrangThaiMoi <> N'HOAT_DONG'
           AND EXISTS (SELECT 1 FROM dbo.CHITIETDATSAN
                       WHERE MaSan = @MaSan
                         AND TrangThai IN (N'CHO_XAC_NHAN', N'DA_XAC_NHAN', N'DA_DEN_SAN')
                         AND NgaySuDung <= @DenNgay
                         AND CAST(NgaySuDung AS DATETIME) + CAST(GioKetThuc AS DATETIME) > @BayGio)
            THROW 50043, N'Sân còn lượt đặt chưa chơi, hãy hủy hoặc chuyển lịch cho khách trước.', 1;

        UPDATE dbo.SAN SET TrangThai = @TrangThaiMoi WHERE MaSan = @MaSan;

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO


-- Test 1: mở lại sân SN008 đang bảo trì
BEGIN TRAN;      -- ROLLBACK ở cuối trả dữ liệu về như cũ
EXEC dbo.sp_CapNhatTrangThaiSan @MaSan = 'SN008', @TrangThaiMoi = N'HOAT_DONG';
SELECT MaSan, TrangThai FROM dbo.SAN WHERE MaSan = 'SN008';
ROLLBACK;

-- Test 2: bị chặn, sân không tồn tại, lỗi 50042
EXEC dbo.sp_CapNhatTrangThaiSan @MaSan = 'SN999', @TrangThaiMoi = N'BAO_TRI';



