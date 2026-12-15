# Sports Booking Management System
Hệ thống quản lý sân thể thao (Cầu lông, Pickleball, Bóng đá) và đặt lịch trực tuyến.

## Công nghệ sử dụng
- **Database:** Microsoft SQL Server 2022
- **Backend:** Java 21, Spring Boot 3.x, Spring Data JPA, Flyway(Migration), Spring Security
- **Frontend:** React 18, TypeScript, Tailwind CSS
- **Testing & Tools:** JUnit 5, Testcontainers, Docker, Postman, Swagger

## Hướng dẫn chạy dự án
1. Sao chép file cấu hình môi trường: `cp .env.example .env`
2. Khởi chạy CSDL và dịch vụ: `docker-compose up -d`
3. Chạy Backend: `cd app/backend && ./mvnw spring-boot:run`
4. Chạy Frontend: `cd app/frontend && npm install && npm run dev`