SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;   -- bắt buộc ON vì bảng có chỉ mục duy nhất kèm WHERE
GO

/* sp_HuyPhieuDatSan: khách hủy phiếu đặt của chính mình (UC14, BR11).
   Hủy cả phiếu và mọi lượt đặt trong phiếu. Giờ đó lập tức đặt lại được vì các
   phép kiểm tra trùng đều bỏ qua lượt DA_HUY.
   Không tự hoàn tiền: phiếu đã trả tiền thì nhân viên phải hoàn lại cho khách.
   Ví dụ: EXEC dbo.sp_HuyPhieuDatSan @MaPhieuDatSan = 'PD001', @MaKhachHang = 'KH001', @LyDoHuy = N'Bận việc'; */
CREATE PROCEDURE dbo.sp_HuyPhieuDatSan
    @MaPhieuDatSan VARCHAR(10),
    @MaKhachHang   VARCHAR(10),
    @LyDoHuy       NVARCHAR(500) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @ChuPhieu VARCHAR(10), @TrangThai NVARCHAR(20), @MaTaiKhoan VARCHAR(10), @SoSan INT;

    BEGIN TRY
        SELECT @MaTaiKhoan = MaTaiKhoan FROM dbo.KHACHHANG WHERE MaKhachHang = @MaKhachHang;
        EXEC sp_set_session_context N'MaTaiKhoan', @MaTaiKhoan;     -- cho trigger nhật ký

        BEGIN TRANSACTION;

        -- Khóa phiếu để không ai thanh toán hay đổi trạng thái giữa lúc đang hủy
        SELECT @ChuPhieu = MaKhachHang, @TrangThai = TrangThai
        FROM dbo.PHIEUDATSAN WITH (UPDLOCK)
        WHERE MaPhieuDatSan = @MaPhieuDatSan;

        -- Gộp hai trường hợp vào một thông báo để người lạ không dò được mã phiếu.
        IF @ChuPhieu IS NULL OR @MaKhachHang IS NULL OR @ChuPhieu <> @MaKhachHang
            THROW 50021, N'Không tìm thấy phiếu đặt này của bạn.', 1;
        IF @TrangThai = N'DA_HUY'
            THROW 50022, N'Phiếu đã được hủy trước đó.', 1;
        -- Phiếu nhiều lượt: chỉ cần một lượt đã đến sân hoặc đã xong là không cho hủy cả phiếu
        IF @TrangThai = N'DA_HOAN_THANH'
           OR EXISTS (SELECT 1 FROM dbo.CHITIETDATSAN
                      WHERE MaPhieuDatSan = @MaPhieuDatSan
                        AND TrangThai IN (N'DA_DEN_SAN', N'DA_HOAN_THANH'))
            THROW 50023, N'Không được hủy lượt đặt đã đến sân hoặc đã hoàn thành.', 1;     -- BR11

        -- Khóa dòng SAN trước khi đổi lịch của sân, giống sp_TaoPhieuDatSan. Hai procedure cùng đi
        -- qua một "cửa" nên người đặt và người hủy xếp hàng, không deadlock với nhau.
        -- INDEX (PK_SAN): bắt buộc khóa trên khóa chính, đúng chỗ sp_TaoPhieuDatSan khóa. Nếu để SQL
        -- Server tự chọn, nó có thể khóa trên chỉ mục khác và hai bên không thấy khóa của nhau.
        SELECT @SoSan = COUNT(*)
        FROM dbo.SAN WITH (UPDLOCK, INDEX (PK_SAN))
        WHERE MaSan IN (SELECT MaSan FROM dbo.CHITIETDATSAN WHERE MaPhieuDatSan = @MaPhieuDatSan);

        UPDATE dbo.CHITIETDATSAN SET TrangThai = N'DA_HUY'
        WHERE MaPhieuDatSan = @MaPhieuDatSan;

        UPDATE dbo.PHIEUDATSAN SET TrangThai = N'DA_HUY', LyDoHuy = @LyDoHuy
        WHERE MaPhieuDatSan = @MaPhieuDatSan;

        COMMIT TRANSACTION;
        EXEC sp_set_session_context N'MaTaiKhoan', NULL;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        EXEC sp_set_session_context N'MaTaiKhoan', NULL;
        THROW;
    END CATCH
END;
GO


/* ==================== TEST ====================*/
-- TRƯỜNG HỢP 1: khách hủy phiếu của mình
-- Mong đợi: phiếu và lượt đặt đều DA_HUY, có lý do hủy
DECLARE @MaSan VARCHAR(10) = (SELECT MIN(MaSan) FROM dbo.SAN WHERE TrangThai = N'HOAT_DONG');
DECLARE @MaKhach VARCHAR(10) = (SELECT MIN(kh.MaKhachHang) FROM dbo.KHACHHANG kh
                                JOIN dbo.TAIKHOAN tk ON tk.MaTaiKhoan = kh.MaTaiKhoan
                                WHERE tk.TrangThai = N'HOAT_DONG');
DECLARE @Ngay DATE = DATEADD(DAY, 40, GETDATE());        -- 40 ngày nữa, dữ liệu mẫu chưa có lượt nào
DECLARE @MaPhieu VARCHAR(10);

BEGIN TRANSACTION;
EXEC dbo.sp_TaoPhieuDatSan @MaKhach, @MaSan, @Ngay, '17:00', '19:00', @MaPhieuDatSan = @MaPhieu OUTPUT;
EXEC dbo.sp_HuyPhieuDatSan @MaPhieu, @MaKhach, N'Bận việc';
SELECT p.MaPhieuDatSan, p.TrangThai AS TrangThaiPhieu, ct.TrangThai AS TrangThaiLuot, p.LyDoHuy
FROM dbo.PHIEUDATSAN p
JOIN dbo.CHITIETDATSAN ct ON ct.MaPhieuDatSan = p.MaPhieuDatSan
WHERE p.MaPhieuDatSan = @MaPhieu;
ROLLBACK TRANSACTION;

-- TRƯỜNG HỢP 2: hủy phiếu đã chơi xong (BR11)
-- Mong đợi: lỗi 50023, không được hủy
DECLARE @MaPhieu VARCHAR(10);
DECLARE @MaKhach VARCHAR(10);
SELECT TOP (1) @MaPhieu = MaPhieuDatSan, @MaKhach = MaKhachHang
FROM dbo.PHIEUDATSAN WHERE TrangThai = N'DA_HOAN_THANH' ORDER BY MaPhieuDatSan;

BEGIN TRY
    BEGIN TRANSACTION;
    EXEC dbo.sp_HuyPhieuDatSan @MaPhieu, @MaKhach, N'Thử hủy';
    SELECT N'SAI: đáng lẽ phải bị chặn' AS KetQua;
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    SELECT ERROR_NUMBER() AS MaLoi, ERROR_MESSAGE() AS ThongBao;
END CATCH;

-- Test 1: khách hủy phiếu của mình, phiếu thành DA_HUY
BEGIN TRAN;      -- ROLLBACK ở cuối trả dữ liệu về như cũ
EXEC dbo.sp_HuyPhieuDatSan @MaPhieuDatSan = 'PD120', @MaKhachHang = 'KH001', @LyDoHuy = N'Bận việc';
SELECT MaPhieuDatSan, TrangThai, LyDoHuy FROM dbo.PHIEUDATSAN WHERE MaPhieuDatSan = 'PD120';
ROLLBACK;

-- Test 2: bị chặn, phiếu đã chơi xong thì không hủy được, lỗi 50023
EXEC dbo.sp_HuyPhieuDatSan @MaPhieuDatSan = 'PD001', @MaKhachHang = 'KH014', @LyDoHuy = N'Bận việc';


