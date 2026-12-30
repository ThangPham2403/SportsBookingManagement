﻿/* =====================================================================
   VuiSport - performance/indexes.sql
   7 CHỈ MỤC TĂNG TỐC. CHẠY SAU: 01_schema_full.sql (có seed hay chưa đều được).
   Chạy lại nhiều lần không sao.

   LOẠI CHỈ MỤC (slide 11)
   - composite (nhiều cột khóa)      : 1, 2, 4
   - covering (INCLUDE đủ cột cần)   : 1, 2, 3, 4, 6, 7
   - partial (SQL Server gọi là filtered, có WHERE) : 7

   PRIMARY KEY và UNIQUE tự có chỉ mục. Khóa ngoại thì SQL Server KHÔNG tự tạo,
   nên phải tạo thêm cho những khóa ngoại hay dùng để tìm.
   Lược đồ gốc còn có 3 chỉ mục duy nhất UX_... để chặn dữ liệu sai.

   CÁCH ĐỌC: cột trong ngoặc là KHÓA, dùng để tìm và sắp xếp. Cột trong INCLUDE
   chỉ được chép kèm để khỏi quay lại bảng gốc lấy (bước Key Lookup).
   ===================================================================== */
USE SportBookingDB;
GO

-- Bắt buộc ON khi tạo chỉ mục có điều kiện WHERE
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

-- 1. Xem lịch của một sân trong một khoảng ngày, gồm cả lượt đã hủy (UC22).
-- UX_CTDS_San_Ngay_GioBatDau cũng có ba cột khóa này nhưng dùng để CHẶN trùng giờ
-- và KHÔNG chứa lượt đã hủy, nên câu xem đủ mọi lượt không dùng được nó.
CREATE INDEX IX_CTDatSan_San_ThoiGian
    ON dbo.CHITIETDATSAN (MaSan, NgaySuDung, GioBatDau)
    INCLUDE (GioKetThuc, MaPhieuDatSan, TrangThai);

-- 2. Lịch sử đặt sân của một khách, mới nhất trước (UC22).
-- MaKhachHang đứng trước vì lọc bằng "=". NgayTao DESC đứng sau để kết quả có
-- sẵn thứ tự, không phải sắp xếp lại.
CREATE INDEX IX_PHIEUDATSAN_KhachHang_Ngay
    ON dbo.PHIEUDATSAN (MaKhachHang, NgayTao DESC) INCLUDE (TrangThai);

-- 3. Tính số tiền đã trả của một phiếu trước khi nhận thêm thanh toán (BR12).
CREATE INDEX IX_THANHTOAN_PhieuDatSan
    ON dbo.THANHTOAN (MaPhieuDatSan) INCLUDE (SoTien, TrangThai);

-- 4. Kiểm tra sân có lịch bảo trì trong khoảng giờ muốn đặt không (BR07).
CREATE INDEX IX_BAOTRISAN_San_ThoiGian
    ON dbo.BAOTRISAN (MaSan, ThoiGianBatDau) INCLUDE (ThoiGianKetThuc, TrangThai);

-- 5. Xem nhật ký hệ thống theo thời gian.
-- Không INCLUDE NoiDung vì cột này dài, chép kèm thì chỉ mục to gần bằng bảng.
CREATE INDEX IX_NHATKYHETHONG_ThoiDiem
    ON dbo.NHATKYHETHONG (ThoiDiemThucHien);

-- 6. Lấy các lượt đặt của một phiếu và tính tiền sân. Khóa ngoại hay dùng để JOIN nhất.
CREATE INDEX IX_CTDatSan_PhieuDatSan
    ON dbo.CHITIETDATSAN (MaPhieuDatSan) INCLUDE (MaSan, ThanhTien, TrangThai);

-- 7. Thống kê tiền thực thu theo thời gian (UC21).
-- PARTIAL: chỉ chứa giao dịch THANH_CONG nên nhỏ và nhanh hơn.
CREATE INDEX IX_THANHTOAN_DoanhThu
    ON dbo.THANHTOAN (ThoiDiemThanhToan) INCLUDE (SoTien, MaPhieuDatSan)
    WHERE TrangThai = N'THANH_CONG';
GO

-- KIỂM TRA: phải ra 7 dòng
SELECT OBJECT_NAME(object_id) AS TenBang, name AS TenChiMuc, filter_definition AS DieuKien
FROM sys.indexes
WHERE name LIKE N'IX[_]%' AND OBJECTPROPERTY(object_id, 'IsUserTable') = 1
ORDER BY TenBang, TenChiMuc;
GO
