SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;   -- bắt buộc ON vì bảng có chỉ mục duy nhất kèm WHERE
GO

/* sp_ThongKeDoanhThu: doanh thu sân theo cơ sở và loại thể thao trong một khoảng ngày (UC21).
   Cùng cách tính với queries.sql: chỉ cộng lượt DA_HOAN_THANH, theo ngày sử dụng sân,
   chưa gồm dịch vụ và chưa trừ khuyến mãi.
   Chỉ có một câu SELECT, không ghi gì, nên không cần BEGIN TRANSACTION.
   Ví dụ: EXEC dbo.sp_ThongKeDoanhThu @TuNgay = '2026-12-01', @DenNgay = '2026-12-31';
          EXEC dbo.sp_ThongKeDoanhThu '2026-12-01', '2026-12-31', @MaCoSo = 'CS001'; */
CREATE OR ALTER PROCEDURE dbo.sp_ThongKeDoanhThu
    @TuNgay  DATE,
    @DenNgay DATE,
    @MaCoSo  VARCHAR(10) = NULL        -- NULL = tất cả cơ sở
AS
BEGIN
    SET NOCOUNT ON;

    IF @TuNgay IS NULL OR @DenNgay IS NULL OR @TuNgay > @DenNgay
        THROW 50051, N'Khoảng thời gian không hợp lệ: ngày bắt đầu phải trước hoặc bằng ngày kết thúc.', 1;

    SELECT s.MaCoSo, s.TenCoSo, s.TenLoaiTheThao,
           COUNT(ct.MaChiTietDatSan)    AS SoLuot,
           ISNULL(SUM(ct.ThanhTien), 0) AS DoanhThu
    FROM dbo.vw_ThongTinSan s
    -- LEFT JOIN: nơi không có khách trong khoảng này vẫn hiện, doanh thu bằng 0
    LEFT JOIN dbo.CHITIETDATSAN ct ON ct.MaSan = s.MaSan
                                  AND ct.TrangThai = N'DA_HOAN_THANH'
                                  AND ct.NgaySuDung BETWEEN @TuNgay AND @DenNgay
    WHERE @MaCoSo IS NULL OR s.MaCoSo = @MaCoSo
    GROUP BY s.MaCoSo, s.TenCoSo, s.MaLoaiTheThao, s.TenLoaiTheThao
    ORDER BY s.TenCoSo, DoanhThu DESC;
END;
GO


-- Test 1: doanh thu tháng 12/2026 (đổi sang tháng bạn nạp dữ liệu mẫu nếu ra toàn 0)
EXEC dbo.sp_ThongKeDoanhThu @TuNgay = '2026-12-01', @DenNgay = '2026-12-31';

-- Test 2: bị chặn, ngày bắt đầu sau ngày kết thúc, lỗi 50051
EXEC dbo.sp_ThongKeDoanhThu @TuNgay = '2026-12-31', @DenNgay = '2026-12-01';
