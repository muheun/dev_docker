# Oracle 11g JDBC 드라이버

Oracle 11g XE 데이터베이스 연결을 위한 JDBC 드라이버입니다.

## 포함된 드라이버

### 1. ojdbc6.jar (2.6MB)
- **용도**: Oracle 11g 데이터베이스 연결을 위한 메인 JDBC 드라이버
- **버전**: 11.2.0.4
- **Java 호환성**: Java 6 이상
- **설명**: Oracle 11g와 완전 호환되는 공식 JDBC 드라이버

### 2. orai18n.jar (1.6MB)
- **용도**: Oracle 국제화(Internationalization) 지원 라이브러리
- **버전**: 11.2.0.4
- **설명**: 다국어 문자셋 및 지역화 기능 지원

## 사용 방법

### Java 프로젝트에서 사용
```java
// 드라이버 로드
Class.forName("oracle.jdbc.driver.OracleDriver");

// 연결 URL
String url = "jdbc:oracle:thin:@localhost:11521:XE";
String username = "system";
String password = "oracle";

// 연결 생성
Connection conn = DriverManager.getConnection(url, username, password);
```

### Maven 의존성 (참고용)
```xml
<dependency>
    <groupId>com.oracle.database.jdbc</groupId>
    <artifactId>ojdbc6</artifactId>
    <version>11.2.0.4</version>
</dependency>
<dependency>
    <groupId>com.oracle.database.nls</groupId>
    <artifactId>orai18n</artifactId>
    <version>11.2.0.4</version>
</dependency>
```

### Spring Boot application.properties
```properties
spring.datasource.driver-class-name=oracle.jdbc.OracleDriver
spring.datasource.url=jdbc:oracle:thin:@localhost:11521:XE
spring.datasource.username=system
spring.datasource.password=oracle
```

## 연결 정보

### 기본 설정
- **호스트**: localhost
- **포트**: 11521
- **SID**: XE
- **사용자**: system / oracle (개발용)

### 개발용 사용자 (생성 후)
- **사용자**: devuser
- **비밀번호**: dev123!

## 주의사항

1. **라이센스**: 이 드라이버들은 Oracle의 상용 라이센스에 따라 배포됩니다.
2. **보안**: 개발 환경에서만 사용하시고, 운영 환경에서는 적절한 보안 설정을 적용하세요.
3. **한글 지원**: orai18n.jar를 포함하여 한글 및 유니코드 문자를 완전히 지원합니다.

## 파일 위치
```
oracle/
├── jdbc/
│   ├── ojdbc6.jar      # 메인 JDBC 드라이버
│   ├── orai18n.jar     # 국제화 지원 라이브러리
│   └── README.md       # 이 파일
```

## 테스트 연결
드라이버가 올바르게 작동하는지 확인하려면:
1. Oracle 컨테이너가 실행 중인지 확인: `docker ps | grep dev-oracle1`
2. 데이터베이스 상태 확인: `docker logs dev-oracle1`
3. SQL 클라이언트나 애플리케이션에서 연결 테스트

## 문제 해결

### ClassNotFoundException 발생 시
- 클래스패스에 ojdbc6.jar가 포함되어 있는지 확인
- IDE에서 라이브러리를 프로젝트에 추가했는지 확인

### 한글 깨짐 현상 발생 시
- orai18n.jar가 클래스패스에 포함되어 있는지 확인
- 연결 URL에 문자셋 설정 추가: `?characterEncoding=UTF-8`