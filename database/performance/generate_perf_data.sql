﻿/* =====================================================================
   VuiSport - performance/generate_perf_data.sql
   TẠO DATABASE RIÊNG SportBookingDB_Perf ĐỂ ĐO HIỆU NĂNG.
   Không đụng tới dữ liệu trong SportBookingDB.

   Vì sao cần: SportBookingDB chỉ có vài trăm dòng, SQL Server đọc cả bảng
   cũng chỉ mất vài trang nên có hay không có chỉ mục đều nhanh như nhau. Phải có
   khoảng 100.000 dòng mới thấy khác biệt.

   CHẠY SAU: schema, seed V1 + V2, performance/indexes.sql. programmability có hay
   chưa đều được.
   Cần tài khoản sa (hoặc sysadmin) vì có lệnh DBCC CLONEDATABASE.
   Muốn làm lại từ đầu: DROP DATABASE SportBookingDB_Perf; rồi chạy lại file.

   SỐ DÒNG: 5.000 khách, 100.000 phiếu, 100.000 lượt đặt, 100.000 thanh toán,
   100.000 dòng nhật ký, mỗi sân đang hoạt động 1.000 đợt bảo trì.
   ===================================================================== */
USE master;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

-- Chốt an toàn: điều kiện không đủ thì dừng, không chạy phần còn lại
IF DB_ID(N'SportBookingDB_Perf') IS NOT NULL
BEGIN
    RAISERROR(N'SportBookingDB_Perf đã tồn tại. Xóa database đó trước nếu muốn tạo lại.', 16, 1);
    SET NOEXEC ON;
END;
GO
IF (SELECT COUNT(*) FROM SportBookingDB.sys.indexes i
    JOIN SportBookingDB.sys.tables t ON t.object_id = i.object_id
    WHERE i.name LIKE N'IX[_]%') <> 7
BEGIN
    RAISERROR(N'SportBookingDB không có đúng 7 chỉ mục IX_. Chạy performance/indexes.sql trước.', 16, 1);
    SET NOEXEC ON;
END;
GO

/* ---------- 1. SAO CHÉP CẤU TRÚC ----------
   CLONEDATABASE chép bảng, ràng buộc, chỉ mục, trigger, procedure nhưng KHÔNG
   chép dữ liệu. Nhờ vậy database đo luôn có cấu trúc giống hệt database thật.
   NO_STATISTICS: không chép thống kê cũ, vì nó mô tả bảng vài trăm dòng. */
DBCC CLONEDATABASE (SportBookingDB, SportBookingDB_Perf) WITH NO_STATISTICS, NO_QUERYSTORE;
GO
ALTER DATABASE SportBookingDB_Perf SET READ_WRITE;       -- bản sao mặc định chỉ cho đọc
ALTER DATABASE SportBookingDB_Perf SET RECOVERY SIMPLE;  -- file log không phình to khi nạp dữ liệu
GO
USE SportBookingDB_Perf;
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;

/* ---------- 2. CHÉP DANH MỤC từ database thật ---------- */
INSERT INTO dbo.TAIKHOAN            SELECT * FROM SportBookingDB.dbo.TAIKHOAN;
INSERT INTO dbo.NHANVIEN            SELECT * FROM SportBookingDB.dbo.NHANVIEN;
INSERT INTO dbo.COSOTHETHAO         SELECT * FROM SportBookingDB.dbo.COSOTHETHAO;
INSERT INTO dbo.KHUVUC              SELECT * FROM SportBookingDB.dbo.KHUVUC;
INSERT INTO dbo.LOAITHETHAO         SELECT * FROM SportBookingDB.dbo.LOAITHETHAO;
INSERT INTO dbo.LOAISAN             SELECT * FROM SportBookingDB.dbo.LOAISAN;
INSERT INTO dbo.SAN                 SELECT * FROM SportBookingDB.dbo.SAN;
INSERT INTO dbo.PHUONGTHUCTHANHTOAN SELECT * FROM SportBookingDB.dbo.PHUONGTHUCTHANHTOAN;

/* ---------- 3. DÃY SỐ 1..100000 ----------
   CROSS JOIN ghép mọi cặp dòng của hai bảng hệ thống, thừa đủ 100.000 dòng.
   Mã trong database này viết thẳng, ví dụ PD100001, không lấy từ SEQUENCE, nên
   không bị giới hạn 9999. Bắt đầu từ 100001 để mọi mã dài bằng nhau. */
SELECT TOP (100000) CAST(ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS INT) AS i
INTO #So
FROM sys.all_columns a CROSS JOIN sys.all_columns b;

/* ---------- 4. 5.000 KHÁCH, mỗi khách một tài khoản ---------- */
INSERT INTO dbo.TAIKHOAN (MaTaiKhoan, TenDangNhap, MatKhauHash)
SELECT CONCAT('TK', 100000 + i), CONCAT(N'khachperf', i), N'khong-dang-nhap-duoc'
FROM #So WHERE i <= 5000;

INSERT INTO dbo.KHACHHANG (MaKhachHang, HoTen, SoDienThoai, DiaChi, MaTaiKhoan)
SELECT CONCAT('KH', 100000 + i),
       CONCAT(CHOOSE(i % 5 + 1, N'Nguyễn', N'Trần', N'Lê', N'Phạm', N'Đặng'), N' ',
              CHOOSE(i % 7 + 1, N'Minh Anh', N'Quang Huy', N'Thu Hà', N'Đức Mạnh', N'Ngọc Lan', N'Hải Đăng', N'Khánh Vy')),
       CONCAT('09', 10000000 + i), N'Hà Nội', CONCAT('TK', 100000 + i)
FROM #So WHERE i <= 5000;

/* ---------- 5. KẾ HOẠCH 100.000 LƯỢT ĐẶT ----------
   Một "ô lịch" = một ngày + một sân + một ca 2 tiếng. Mỗi số i nhận đúng một ô
   khác nhau, nên không thể trùng lịch (BR06).
   Mỗi ngày có (số sân x 8 ca) ô. Lấy cách 3 ô một (i * 3) để sân kín khoảng 1/3,
   trải lùi về quá khứ, kết thúc vào hôm nay. */
SELECT ROW_NUMBER() OVER (ORDER BY MaSan) - 1 AS stt, MaSan
INTO #San FROM dbo.SAN WHERE TrangThai = N'HOAT_DONG';
DECLARE @SoSan INT = (SELECT COUNT(*) FROM #San);
DECLARE @HomNay DATE = CAST(GETDATE() AS DATE);

SELECT s.i, sn.MaSan,
       DATEADD(DAY, -(o.SoO / (8 * @SoSan)), @HomNay) AS NgaySuDung,
       CHOOSE(o.SoO % 8 + 1, 5, 7, 9, 11, 13, 15, 17, 19) AS GioVao,
       CASE WHEN s.i % 10 = 0 THEN N'DA_HUY' ELSE N'DA_HOAN_THANH' END AS TrangThai,
       200000 + s.i % 5 * 50000 AS Tien,
       CONCAT('KH', 100001 + s.i % 5000) AS MaKhachHang          -- mỗi khách 20 phiếu
INTO #KeHoach
FROM #So s
CROSS APPLY (SELECT s.i * 3 AS SoO) o
JOIN #San sn ON sn.stt = o.SoO / 8 % @SoSan;

/* ---------- 6. GHI DỮ LIỆU, cha trước con sau ----------
   Mọi CHECK, khóa ngoại và trigger trên CHITIETDATSAN (nếu đã tạo) vẫn bật: nạp
   được nghĩa là dữ liệu đúng ràng buộc.
   Chỉ tạm tắt trigger ghi nhật ký, vì nó ghi mọi dòng vào cùng thời điểm hiện tại.
   Nhật ký được tạo ở mục 8 với thời gian trải đều. */
DISABLE TRIGGER ALL ON dbo.PHIEUDATSAN;
DISABLE TRIGGER ALL ON dbo.THANHTOAN;

INSERT INTO dbo.PHIEUDATSAN (MaPhieuDatSan, MaKhachHang, NgayTao, TrangThai)
SELECT CONCAT('PD', 100000 + i), MaKhachHang,
       DATEADD(MINUTE, i % 720, DATEADD(DAY, -2, CAST(NgaySuDung AS DATETIME2(0)))), TrangThai
FROM #KeHoach;

INSERT INTO dbo.CHITIETDATSAN (MaChiTietDatSan, MaPhieuDatSan, MaSan, NgaySuDung, GioBatDau, GioKetThuc,
                               DonGiaApDung, ThanhTien, TrangThai)
SELECT CONCAT('CD', 100000 + i), CONCAT('PD', 100000 + i), MaSan, NgaySuDung,
       TIMEFROMPARTS(GioVao, 0, 0, 0, 0), TIMEFROMPARTS(GioVao + 2, 0, 0, 0, 0),
       Tien / 2, Tien, TrangThai
FROM #KeHoach;

-- Phiếu hủy thì được hoàn tiền, còn lại trả đủ khi chơi xong
INSERT INTO dbo.THANHTOAN (MaThanhToan, MaPhieuDatSan, MaPhuongThuc, SoTien, ThoiDiemThanhToan, TrangThai)
SELECT CONCAT('TT', 100000 + i), CONCAT('PD', 100000 + i),
       (SELECT MIN(MaPhuongThuc) FROM dbo.PHUONGTHUCTHANHTOAN), Tien,
       DATEADD(HOUR, GioVao + 2, CAST(NgaySuDung AS DATETIME2(0))),
       CASE WHEN TrangThai = N'DA_HUY' THEN N'HOAN_TIEN' ELSE N'THANH_CONG' END
FROM #KeHoach;

/* ---------- 7. ĐỢT BẢO TRÌ ----------
   Mỗi sân vệ sinh ban đêm 22:30-04:30: 990 đêm đã qua và 10 đêm tới */
INSERT INTO dbo.BAOTRISAN (MaBaoTri, MaSan, ThoiGianBatDau, ThoiGianKetThuc, NoiDung, TrangThai)
SELECT CONCAT('BT', 100000 + ROW_NUMBER() OVER (ORDER BY d.i, sn.stt)), sn.MaSan,
       m.BatDau, DATEADD(HOUR, 6, m.BatDau), N'Vệ sinh sân ban đêm',
       CASE WHEN d.i > 990 THEN N'DU_KIEN' ELSE N'DA_HOAN_THANH' END
FROM #So d
CROSS JOIN #San sn
CROSS APPLY (SELECT DATEADD(MINUTE, 1350, DATEADD(DAY, d.i - 991, CAST(@HomNay AS DATETIME2(0)))) AS BatDau) m
WHERE d.i <= 1000;

/* ---------- 8. 100.000 DÒNG NHẬT KÝ, mỗi phiếu một dòng ---------- */
INSERT INTO dbo.NHATKYHETHONG (MaTaiKhoan, HanhDong, BangDuLieu, MaBanGhi, ThoiDiemThucHien, NoiDung)
SELECT kh.MaTaiKhoan, N'TAO_PHIEU', N'PHIEUDATSAN', p.MaPhieuDatSan, p.NgayTao, N'Khách tạo phiếu đặt sân'
FROM dbo.PHIEUDATSAN p
JOIN dbo.KHACHHANG kh ON kh.MaKhachHang = p.MaKhachHang
ORDER BY p.NgayTao;

-- Nạp xong, bật lại trigger
ENABLE TRIGGER ALL ON dbo.PHIEUDATSAN;
ENABLE TRIGGER ALL ON dbo.THANHTOAN;

DROP TABLE #So, #San, #KeHoach;

/* ---------- 9. CẬP NHẬT THỐNG KÊ ----------
   Thống kê cho SQL Server biết bảng có bao nhiêu dòng, giá trị phân bố ra sao,
   để nó chọn đúng cách chạy. FULLSCAN: đọc hết, không lấy mẫu. */
UPDATE STATISTICS dbo.PHIEUDATSAN   WITH FULLSCAN;
UPDATE STATISTICS dbo.CHITIETDATSAN WITH FULLSCAN;
UPDATE STATISTICS dbo.THANHTOAN     WITH FULLSCAN;
UPDATE STATISTICS dbo.BAOTRISAN     WITH FULLSCAN;
UPDATE STATISTICS dbo.NHATKYHETHONG WITH FULLSCAN;
GO

USE SportBookingDB_Perf;
SELECT (SELECT COUNT(*) FROM dbo.KHACHHANG)     AS Khach,
       (SELECT COUNT(*) FROM dbo.PHIEUDATSAN)   AS Phieu,
       (SELECT COUNT(*) FROM dbo.CHITIETDATSAN) AS LuotDat,
       (SELECT COUNT(*) FROM dbo.THANHTOAN)     AS ThanhToan,
       (SELECT COUNT(*) FROM dbo.BAOTRISAN)     AS BaoTri,
       (SELECT COUNT(*) FROM dbo.NHATKYHETHONG) AS NhatKy;



