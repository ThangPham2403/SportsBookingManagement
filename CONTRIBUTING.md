# Phân công nhiệm vụ nhóm & Quy tắc làm việc

## 1. Bảng phân công thành viên
| Thành viên | Tài khoản GitHub | Vai trò chính | Phụ trách chuyên môn & SQL |
| :--- | :--- | :--- | :--- |
| Phạm Đức Thắng | `@ThangPham2403` | Trưởng nhóm / Phân tích | Use Case, Quy tắc nghiệp vụ, Review PR, Tích hợp |
| Thành viên B | `@hienhiennguyen1232010` | Thiết kế CSDL | ERD, Chuẩn hóa 3NF, DDL (`migrations/`), `seed/` |
| Thành viên C | `@vuhongnhung2403` | DBA / Lập trình CSDL | View, SP, Function, Trigger, Index, Security, Backup |
| Thành viên D | `@haveyChien` | Backend Developer | Spring Boot, Entity/JPA, Flyway, REST API, Security |
| Thành viên E | `@Anh2032026` | Frontend & Kiểm thử | React + TS, Giao diện, JUnit/Testcontainers, Docker |

## 2. Quy tắc Git bắt buộc
- Không commit trực tiếp vào nhánh `main`.
- Mỗi chức năng tạo một nhánh riêng (`feat/ten-chuc-nang` hoặc `fix/ten-loi`).
- Tạo Pull Request (PR) và có tối thiểu **1 thành viên khác review** trước khi Merge.
- Tuyệt đối không commit file `.env` hoặc mật khẩu thật lên repository.
