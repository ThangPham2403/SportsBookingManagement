﻿/* =====================================================================
   VuiSport - performance/query_before.sql
   ĐO 7 TRUY VẤN KHI CHƯA CÓ CHỈ MỤC TĂNG TỐC.
   CHẠY SAU: generate_perf_data.sql. Chạy trên SportBookingDB_Perf.
   7 truy vấn Q1-Q7 giống hệt trong query_after.sql.
   ===================================================================== */
USE SportBookingDB_Perf;
GO

-- DISABLE = tắt chỉ mục: xóa dữ liệu chỉ mục, chỉ giữ định nghĩa. SQL Server
-- không dùng được nữa, giống như chưa từng tạo.
ALTER INDEX IX_CTDatSan_San_ThoiGian       ON dbo.CHITIETDATSAN  DISABLE;
ALTER INDEX IX_PHIEUDATSAN_KhachHang_Ngay  ON dbo.PHIEUDATSAN    DISABLE;
ALTER INDEX IX_THANHTOAN_PhieuDatSan       ON dbo.THANHTOAN      DISABLE;
ALTER INDEX IX_BAOTRISAN_San_ThoiGian      ON dbo.BAOTRISAN      DISABLE;
ALTER INDEX IX_NHATKYHETHONG_ThoiDiem      ON dbo.NHATKYHETHONG  DISABLE;
ALTER INDEX IX_CTDatSan_PhieuDatSan        ON dbo.CHITIETDATSAN  DISABLE;
ALTER INDEX IX_THANHTOAN_DoanhThu          ON dbo.THANHTOAN      DISABLE;
GO

-- STATISTICS IO: số trang 8 KB phải đọc (logical reads), con số ổn định nhất để so sánh
-- STATISTICS TIME: thời gian CPU và thời gian chờ thật (elapsed time)
-- Kết quả nằm ở tab Messages. Muốn xem kế hoạch thực thi: bấm Ctrl+M rồi F5.
SET NOCOUNT ON;
SET STATISTICS IO ON;
SET STATISTICS TIME ON;
GO

PRINT N'--- Q1: 10 phiếu gần nhất của một khách (UC22) ---';
SELECT TOP (10) MaPhieuDatSan, NgayTao, TrangThai
FROM dbo.PHIEUDATSAN
WHERE MaKhachHang = 'KH102500'
ORDER BY NgayTao DESC;
GO

PRINT N'--- Q2: các lượt đặt của một phiếu ---';
SELECT MaSan, ThanhTien, TrangThai
FROM dbo.CHITIETDATSAN
WHERE MaPhieuDatSan = 'PD150001';
GO

PRINT N'--- Q3: một phiếu đã trả bao nhiêu tiền (BR12) ---';
SELECT SUM(SoTien) AS DaTra
FROM dbo.THANHTOAN
WHERE MaPhieuDatSan = 'PD150001' AND TrangThai = N'THANH_CONG';
GO

PRINT N'--- Q4: thực thu từng ngày của tháng trước (UC21) ---';
-- EOMONTH(ngày, -2) là ngày cuối của hai tháng trước, cộng 1 ra ngày đầu tháng trước
DECLARE @TuNgay  DATETIME2(0) = DATEADD(DAY, 1, EOMONTH(GETDATE(), -2));
DECLARE @DenNgay DATETIME2(0) = DATEADD(MONTH, 1, @TuNgay);
SELECT CAST(ThoiDiemThanhToan AS DATE) AS Ngay, SUM(SoTien) AS ThucThu
FROM dbo.THANHTOAN
WHERE TrangThai = N'THANH_CONG'
  AND ThoiDiemThanhToan >= @TuNgay AND ThoiDiemThanhToan < @DenNgay
GROUP BY CAST(ThoiDiemThanhToan AS DATE)
ORDER BY Ngay;
GO

PRINT N'--- Q5: các đợt bảo trì sắp tới của một sân (BR07) ---';
DECLARE @MaSan VARCHAR(10) = (SELECT MIN(MaSan) FROM dbo.SAN WHERE TrangThai = N'HOAT_DONG');
SELECT ThoiGianBatDau, ThoiGianKetThuc, TrangThai
FROM dbo.BAOTRISAN
WHERE MaSan = @MaSan
  AND ThoiGianBatDau >= CAST(GETDATE() AS DATE)
  AND TrangThai IN (N'DU_KIEN', N'DANG_THUC_HIEN')
ORDER BY ThoiGianBatDau;
GO

PRINT N'--- Q6: lịch của một sân trong 30 ngày qua, gồm cả lượt hủy (UC22) ---';
DECLARE @MaSan VARCHAR(10) = (SELECT MIN(MaSan) FROM dbo.SAN WHERE TrangThai = N'HOAT_DONG');
SELECT NgaySuDung, GioBatDau, GioKetThuc, MaPhieuDatSan, TrangThai
FROM dbo.CHITIETDATSAN
WHERE MaSan = @MaSan
  AND NgaySuDung >= DATEADD(DAY, -30, CAST(GETDATE() AS DATE))
ORDER BY NgaySuDung, GioBatDau;
GO

PRINT N'--- Q7: nhật ký hệ thống của ngày hôm kia ---';
SELECT ThoiDiemThucHien, MaTaiKhoan, HanhDong, MaBanGhi, NoiDung
FROM dbo.NHATKYHETHONG
WHERE ThoiDiemThucHien >= DATEADD(DAY, -2, CAST(GETDATE() AS DATE))
  AND ThoiDiemThucHien <  DATEADD(DAY, -1, CAST(GETDATE() AS DATE))
ORDER BY ThoiDiemThucHien;
GO

SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
GO
