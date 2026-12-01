# 🐾 Petstagram

> 반려동물 전용 인스타그램 클론 — 강아지·고양이를 키우거나 좋아하는 사람들이 사진을 공유하고 구경하는 모바일 중심 SNS

- 배포: http://ryu.io.kr/dogstagram/ <!-- 확인 필요: 지금도 열려 있는지 -->
- 변경 이력: [`DEVELOPMENT.md`](DEVELOPMENT.md)

## 소개
순수 HTML/CSS/JS + PHP + MySQL로 만든 개인 프로젝트입니다. 모바일 화면(최대 480px) 기준으로 디자인했습니다. (코드 안의 DB 이름·폴더 이름은 이전 이름인 `dogstagram`을 그대로 씁니다.)

## 화면
<!-- 질문 대기: 스크린샷은 샘플 데이터로 새로 촬영해서 docs/screenshots/ 에 추가 (피드, 게시물 상세, 프로필, 업로드) -->

## 주요 기능
- 회원가입·로그인·로그아웃 (세션, 비밀번호 해시 저장), 프로필 편집(별명·관심동물·소개글·프로필 사진)
- **홈 피드**: 내가 팔로우한 사람과 내 게시물만 최신순 / **돋보기(검색)**: 전체 공개 게시물 그리드, 유저·별명 검색
- 게시물 업로드: 사진 **최대 3장**(장당 20MB, 업로드 전 미리보기), 문구 작성, 삭제. 여러 장은 캐러셀로 넘겨보기(터치 스와이프·마우스 드래그)
- 좋아요(버튼·이미지 더블탭, AJAX), 댓글 작성/조회(AJAX, 바텀시트)
- 팔로우/팔로워 목록, 활동 탭(내 게시물에 달린 좋아요·댓글 모음)

## 기술 스택
| 구분 | 사용 기술 |
|---|---|
| Backend | PHP (PDO prepared statement), 세션 인증 |
| Database | MySQL / MariaDB |
| Frontend | HTML, CSS, Vanilla JS (fetch/AJAX) |
| 보안 | CSRF 토큰, `password_hash`, 업로드 MIME 검사(`finfo`), HttpOnly·SameSite 세션 쿠키 |
| 배포 | AWS EC2 |

## 문제 해결
- **CSRF 방어 추가**: 점검해 보니 로그인·가입·업로드·삭제·좋아요·팔로우·댓글 등 상태를 바꾸는 요청에 CSRF 검증이 없었습니다. 세션별 랜덤 토큰을 만들어 폼은 hidden 필드로, AJAX는 `X-CSRF-Token` 헤더로 보내고 서버에서 `hash_equals`로 비교하도록 모든 POST 엔드포인트에 적용했습니다. 토큰이 없거나 틀리면 403을 반환합니다. (변경 이력: `DEVELOPMENT.md`)
- **두 번째 계정 업로드 실패**: 서버의 실제 PHP 업로드 제한이 앱 안내(8MB)보다 낮아, 제한을 넘으면 PHP가 `$_POST`/`$_FILES`를 통째로 비우는 것이 원인이었습니다. 오류 분기를 세분화하고 `.user.ini`로 제한을 조정했습니다.
- **DB 초기화 후 로그인 세션만 남던 문제**: `requireLogin()`이 세션의 `user_id`만 확인하고 DB에 실제 유저가 있는지는 확인하지 않아 화면이 넘어가지 않았습니다. 유저가 없으면 세션을 정리하고 로그인 화면으로 보내도록 수정했습니다.
- **배포 순서 문제**: DB 마이그레이션 없이 PHP 파일만 먼저 올리면 사이트 전체가 404로 보이던 경험을 바탕으로, 배포 전 마이그레이션을 먼저 적용하는 절차를 `DEVELOPMENT.md`에 기록했습니다.

## 실행 방법
1. 요구 사항: PHP(8.3에서 테스트, PDO·fileinfo 확장), MySQL 5.7+ 또는 MariaDB
2. DB 생성: `mysql -u root -p < sql/schema.sql` (users·posts·likes·comments·follows·post_images 테이블 포함)
3. 접속 정보: `config/database.example.php`를 `config/database.php`로 복사해 `DB_HOST/DB_NAME/DB_USER/DB_PASS` 수정 (`config/database.php`는 `.gitignore` 대상)
4. 업로드 폴더(`uploads/avatars`, `uploads/posts`)에 쓰기 권한 부여
5. 실행: `php -S localhost:8000` 후 `http://localhost:8000/register.php` 접속

※ 이미 이전 버전으로 운영 중이던 DB에는 게시물 다중 이미지용 `sql/migration_v3.sql`만 추가 적용하면 됩니다.

## 테스트
CSRF 방어가 실제로 동작하는지 확인하는 스크립트(23개 검사)가 `tests/csrf_test.sh`에 있습니다. 토큰 없는 요청이 403으로 막히는지, 올바른 토큰은 통과하는지를 가입·로그인·업로드·삭제·좋아요·팔로우·댓글 요청별로 확인합니다.
```bash
php -S 127.0.0.1:8080 &                       # 로컬 서버
TEST_DB=<테스트용DB> bash tests/csrf_test.sh   # ⚠ 해당 DB의 alice/bob/carol 계정을 지우고 다시 만듦 — 운영 DB 금지
```

## AI 활용
- **직접 한 일**: 서비스 기획, 기능 결정, 검토
- **AI(Claude)를 활용한 부분**: 에러 확인 및 수정, 코드 구현, CSRF 방어 추가와 테스트
