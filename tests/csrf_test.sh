#!/bin/bash
# CSRF 동작 점검 스크립트 (23개 검사)
# 사용: TEST_DB=<테스트용DB이름> bash tests/csrf_test.sh [base_url] [after|before]
# ⚠ 이 스크립트는 지정한 DB의 users 테이블에서 alice/bob/carol 계정을 지우고 새로 만듭니다.
#    실제 서비스 DB가 아니라 반드시 테스트용 DB(+ php -S 로컬 서버)에서만 실행하세요.
# 필요: mysql 클라이언트(접속 정보는 ~/.my.cnf 등), curl, php
TEST_DB=${TEST_DB:?"TEST_DB 환경변수에 테스트용 DB 이름을 지정하세요"}
BASE=${1:-http://127.0.0.1:8080}; MODE=${2:-after}
J=/tmp/csrf_jar; rm -f ${J}_a ${J}_b
PASS=0; FAIL=0
q() { mysql --default-character-set=utf8mb4 -N "$TEST_DB" -e "$1"; }
tok() { grep -o 'name="csrf_token" value="[^"]*"' | head -1 | sed 's/.*value="//;s/"//'; }
meta() { grep -o 'name="csrf-token" content="[^"]*"' | head -1 | sed 's/.*content="//;s/"//'; }
check() { # 설명, 기대, 실제
  if [ "$2" == "$3" ]; then PASS=$((PASS+1)); printf "  ✅ %-58s (기대 %s, 실제 %s)\n" "$1" "$2" "$3"
  else FAIL=$((FAIL+1)); printf "  ❌ %-58s (기대 %s, 실제 %s)\n" "$1" "$2" "$3"; fi; }
code() { curl -s -o /dev/null -w '%{http_code}' "$@"; }
# 기대값: 토큰 없는 요청이 막혀야 하는 곳. before 모드(수정 전)에선 막히지 않는 게 정상이므로 '취약 확인'
BLOCK=403; [ "$MODE" == "before" ] && BLOCK=200

q "DELETE FROM users WHERE username IN ('alice','bob','carol')"
H=$(php -r 'echo password_hash("pass1234", PASSWORD_DEFAULT);')
q "INSERT INTO users (username,email,password_hash) VALUES ('alice','a@t.com','$H'),('bob','b@t.com','$H')"
AID=$(q "SELECT id FROM users WHERE username='alice'"); BID=$(q "SELECT id FROM users WHERE username='bob'")
isin() { # 쿠키 jar로 index.php 접근 시 200이면 로그인 상태
  [ "$(code -b "$1" $BASE/index.php)" == "200" ] && echo yes || echo no; }
login() { rm -f "$2"; T=$(curl -s -c "$2" $BASE/login.php | tok); curl -s -b "$2" -c "$2" -o /dev/null -d "csrf_token=$T&username=$1&password=pass1234" $BASE/login.php; }

echo "== 회원가입 / 로그인 (새 쿠키로 각각 시험)"
rm -f ${J}_x; curl -s -c ${J}_x -o /dev/null $BASE/register.php
curl -s -b ${J}_x -c ${J}_x -o /dev/null -d "username=carol&email=c@t.com&password=pass1234" $BASE/register.php
want=0; [ "$MODE" == "before" ] && want=1
check "가입: 토큰 없이 가입 시도 → 만들어진 계정 수" $want "$(q "SELECT COUNT(*) FROM users WHERE username='carol'")"
q "DELETE FROM users WHERE username='carol'"
rm -f ${J}_x; T=$(curl -s -c ${J}_x $BASE/register.php | tok)
curl -s -b ${J}_x -c ${J}_x -o /dev/null -d "csrf_token=$T&username=carol&email=c@t.com&password=pass1234" $BASE/register.php
check "가입: 올바른 토큰으로 가입 → 만들어진 계정 수" 1 "$(q "SELECT COUNT(*) FROM users WHERE username='carol'")"
rm -f ${J}_x; curl -s -c ${J}_x -o /dev/null $BASE/login.php
curl -s -b ${J}_x -c ${J}_x -o /dev/null -d "username=alice&password=pass1234" $BASE/login.php
want=no; [ "$MODE" == "before" ] && want=yes
check "로그인: 토큰 없이 로그인 시도 → 로그인 상태?" $want "$(isin ${J}_x)"
login alice ${J}_a; check "로그인: 올바른 토큰으로 로그인 → 로그인 상태?" yes "$(isin ${J}_a)"
login bob ${J}_b

q "DELETE FROM posts"; q "INSERT INTO posts (user_id,image_path,caption) VALUES ($BID,'x.png','bob post')"; PID=$(q "SELECT MAX(id) FROM posts")
MT=$(curl -s -b ${J}_a $BASE/index.php | meta)
check "로그인한 페이지에 meta csrf-token이 들어있음" "yes" "$([ -n "$MT" ] && [ "$MODE" == "after" ] && echo yes || ([ "$MODE" == before ] && echo yes))"
BT=$(curl -s -b ${J}_b $BASE/index.php | meta)

echo "== 좋아요 API"
c=$(code -b ${J}_a -d "post_id=$PID" $BASE/api/like.php); check "토큰 없이 좋아요" $BLOCK $c
[ "$MODE" == "before" ] && q "DELETE FROM likes" 
c=$(code -b ${J}_a -H "X-CSRF-Token: wrong" -d "post_id=$PID" $BASE/api/like.php); check "틀린 토큰으로 좋아요" $BLOCK $c
[ "$MODE" == "before" ] && q "DELETE FROM likes"
c=$(code -b ${J}_a -H "X-CSRF-Token: $BT" -d "post_id=$PID" $BASE/api/like.php); check "다른 사용자(bob) 세션의 토큰으로 좋아요" $BLOCK $c
[ "$MODE" == "before" ] && q "DELETE FROM likes"
c=$(code -b ${J}_a -H "X-CSRF-Token: $MT" -d "post_id=$PID" $BASE/api/like.php); check "올바른 토큰으로 좋아요" 200 $c
check "좋아요가 실제로 저장됨" 1 "$(q "SELECT COUNT(*) FROM likes WHERE post_id=$PID AND user_id=$AID")"

echo "== 댓글 API"
q "DELETE FROM comments"
c=$(code -b ${J}_a -d "post_id=$PID&comment=hi" $BASE/api/comment.php); check "토큰 없이 댓글 작성" $BLOCK $c
if [ "$MODE" == "after" ]; then check "  → 댓글이 저장되지 않음" 0 "$(q "SELECT COUNT(*) FROM comments")"; fi
c=$(code -b ${J}_a -H "X-CSRF-Token: $MT" -d "post_id=$PID&comment=hello" $BASE/api/comment.php); check "올바른 토큰으로 댓글 작성" 200 $c
c=$(code -b ${J}_a "$BASE/api/comment.php?post_id=$PID"); check "댓글 목록 조회(GET)는 토큰 없이 가능" 200 $c

echo "== 팔로우 API"
q "DELETE FROM follows"
c=$(code -b ${J}_a -d "user_id=$BID" $BASE/api/follow.php); check "토큰 없이 팔로우" $BLOCK $c
if [ "$MODE" == "after" ]; then check "  → 팔로우가 저장되지 않음" 0 "$(q "SELECT COUNT(*) FROM follows")"; fi
[ "$MODE" == "before" ] && q "DELETE FROM follows"
c=$(code -b ${J}_a -H "X-CSRF-Token: $MT" -d "user_id=$BID" $BASE/api/follow.php); check "올바른 토큰으로 팔로우" 200 $c

echo "== 프로필 편집"
q "UPDATE users SET bio='원래 소개' WHERE id=$AID"
c=$(code -b ${J}_a -F "nickname=hack" -F "bio=해킹됨" $BASE/edit_profile.php)
want="원래 소개"; [ "$MODE" == "before" ] && want="해킹됨"
check "토큰 없이 프로필 수정 시도 후 소개글" "$want" "$(q "SELECT bio FROM users WHERE id=$AID")"
ET=$(curl -s -b ${J}_a $BASE/edit_profile.php | tok)
c=$(code -b ${J}_a -F "csrf_token=$ET" -F "nickname=멍멍" -F "bio=정상 수정" $BASE/edit_profile.php)
check "올바른 토큰으로 프로필 수정" "정상 수정" "$(q "SELECT bio FROM users WHERE id=$AID")"

echo "== 게시물 업로드"
q "DELETE FROM posts WHERE caption IN ('몰래업로드','정상업로드')"
c=$(code -b ${J}_a -F "caption=몰래업로드" -F "images[]=@/home/claude/tests/t.png;type=image/png" $BASE/upload.php)
want=0; [ "$MODE" == "before" ] && want=1
check "토큰 없이 업로드 시도 → 생성된 게시물 수" $want "$(q "SELECT COUNT(*) FROM posts WHERE caption='몰래업로드'")"
UT=$(curl -s -b ${J}_a $BASE/upload.php | tok)
c=$(code -b ${J}_a -F "csrf_token=$UT" -F "caption=정상업로드" -F "images[]=@/home/claude/tests/t.png;type=image/png" $BASE/upload.php)
check "올바른 토큰으로 업로드 → 생성된 게시물 수" 1 "$(q "SELECT COUNT(*) FROM posts WHERE caption='정상업로드'")"

echo "== 게시물 삭제"
DPID=$(q "SELECT id FROM posts WHERE caption='정상업로드'")
c=$(code -b ${J}_a -d "delete=1" "$BASE/post.php?id=$DPID")
want=1; [ "$MODE" == "before" ] && want=0
check "토큰 없이 삭제 시도 → 게시물이 남아있는 수" $want "$(q "SELECT COUNT(*) FROM posts WHERE id=$DPID")"
if [ "$MODE" == "after" ]; then
  PT=$(curl -s -b ${J}_a "$BASE/post.php?id=$DPID" | tok)
  c=$(code -b ${J}_a -d "csrf_token=$PT&delete=1" "$BASE/post.php?id=$DPID")
  check "올바른 토큰으로 삭제 → 남아있는 수" 0 "$(q "SELECT COUNT(*) FROM posts WHERE id=$DPID")"
fi
echo; echo "결과: 통과 $PASS / 실패 $FAIL  (모드: $MODE)"
