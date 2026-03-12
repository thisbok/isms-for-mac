#!/bin/bash

# =============================================================================
# macOS ISMS 화면 잠금 및 자동 로그아웃 설정 스크립트
# =============================================================================
# ISMS 인증 기준에 맞는 화면 보호기 및 자동 로그아웃 정책을 설정합니다.
# 실행 방법: sudo ./setup-screen-lock.sh
# =============================================================================

# set -e 제거: 개별 설정 실패 시에도 나머지 설정 계속 진행

# Root 권한 확인
if [[ $EUID -ne 0 ]]; then
    echo "❌ 이 스크립트는 root 권한으로 실행해야 합니다."
    echo "   사용법: sudo $0"
    exit 1
fi

# 현재 사용자 확인
CURRENT_USER=$(stat -f "%Su" /dev/console)
CURRENT_USER_HOME=$(eval echo ~$CURRENT_USER)

echo "============================================="
echo "macOS ISMS 화면 잠금 및 자동 로그아웃 설정"
echo "============================================="
echo "대상 사용자: $CURRENT_USER"

# -----------------------------------------------------------------------------
# 설정값 정의 (ISMS 기준)
# -----------------------------------------------------------------------------
SCREENSAVER_IDLE_TIME=600      # 화면 보호기 활성화: 10 분 (초)
AUTO_LOGOUT_TIME=600            # 자동 로그아웃: 10 분 (초)

# -----------------------------------------------------------------------------
# 1. 화면 보호기 설정
# -----------------------------------------------------------------------------
echo ""
echo "[1/4] 화면 보호기 설정 중..."

# 사용자별 화면 보호기 설정 (macOS 26: ByHost 위치에 저장)
sudo -u "$CURRENT_USER" defaults -currentHost write com.apple.screensaver idleTime -int $SCREENSAVER_IDLE_TIME

# 결과 검증
ACTUAL_IDLE=$(sudo -u "$CURRENT_USER" defaults -currentHost read com.apple.screensaver idleTime 2>/dev/null || echo "0")
if [[ "$ACTUAL_IDLE" -eq "$SCREENSAVER_IDLE_TIME" ]]; then
    echo "✅ 화면 보호기 활성화 시간: $((SCREENSAVER_IDLE_TIME/60)) 분"
else
    echo "❌ 화면 보호기 설정 실패 (현재값: $ACTUAL_IDLE)"
fi

# -----------------------------------------------------------------------------
# 2. 자동 로그아웃 설정
# -----------------------------------------------------------------------------
echo ""
echo "[2/3] 자동 로그아웃 설정 중..."

# 시스템 전체 자동 로그아웃 설정
defaults write /Library/Preferences/.GlobalPreferences com.apple.autologout.AutoLogOutDelay -int $AUTO_LOGOUT_TIME

# 결과 검증
ACTUAL_LOGOUT=$(defaults read /Library/Preferences/.GlobalPreferences com.apple.autologout.AutoLogOutDelay 2>/dev/null || echo "0")
if [[ "$ACTUAL_LOGOUT" -eq "$AUTO_LOGOUT_TIME" ]]; then
    echo "✅ 자동 로그아웃 시간: $((AUTO_LOGOUT_TIME/60)) 분"
else
    echo "❌ 자동 로그아웃 설정 실패 (현재값: $ACTUAL_LOGOUT)"
fi

# -----------------------------------------------------------------------------
# 3. 추가 보안 설정
# -----------------------------------------------------------------------------
echo ""
echo "[3/3] 추가 보안 설정 중..."

# 자동 로그인 비활성화
defaults delete /Library/Preferences/com.apple.loginwindow autoLoginUser 2>/dev/null || true

# 빠른 사용자 전환 시 로그인 창 표시
defaults write /Library/Preferences/.GlobalPreferences MultipleSessionEnabled -bool false

echo "✅ 자동 로그인 비활성화됨"
echo "✅ 빠른 사용자 전환 제한됨"

# -----------------------------------------------------------------------------
# 터미널/SSH 세션 타임아웃 설정
# -----------------------------------------------------------------------------
echo ""
echo "[추가] 터미널 세션 타임아웃 설정..."

# 사용자 프로필에 TMOUT 추가
PROFILE_FILES=("$CURRENT_USER_HOME/.zshrc" "$CURRENT_USER_HOME/.bash_profile" "$CURRENT_USER_HOME/.bashrc")

for PROFILE in "${PROFILE_FILES[@]}"; do
    if [[ -f "$PROFILE" ]]; then
        # 기존 TMOUT 설정 제거
        sed -i '' '/^export TMOUT=/d' "$PROFILE" 2>/dev/null || true
        # 새 TMOUT 설정 추가
        echo "export TMOUT=$AUTO_LOGOUT_TIME" >> "$PROFILE"
        chown "$CURRENT_USER" "$PROFILE"
        echo "✅ $PROFILE 에 TMOUT 설정 추가됨"
    fi
done

# SSH 서버 설정 (SSH 가 활성화된 경우)
if [[ -f /etc/ssh/sshd_config ]]; then
    # 기존 설정 백업
    cp /etc/ssh/sshd_config /etc/ssh/sshd_config.backup.$(date +%Y%m%d)

    # ClientAliveInterval 설정
    if grep -q "^ClientAliveInterval" /etc/ssh/sshd_config; then
        sed -i '' 's/^ClientAliveInterval.*/ClientAliveInterval 300/' /etc/ssh/sshd_config
    else
        echo "ClientAliveInterval 300" >> /etc/ssh/sshd_config
    fi

    # ClientAliveCountMax 설정
    if grep -q "^ClientAliveCountMax" /etc/ssh/sshd_config; then
        sed -i '' 's/^ClientAliveCountMax.*/ClientAliveCountMax 2/' /etc/ssh/sshd_config
    else
        echo "ClientAliveCountMax 2" >> /etc/ssh/sshd_config
    fi

    echo "✅ SSH 세션 타임아웃 설정됨 (5 분 x 2 회 = 10 분)"
fi

# -----------------------------------------------------------------------------
# 설정 확인
# -----------------------------------------------------------------------------
echo ""
echo "============================================="
echo "설정 확인"
echo "============================================="

echo ""
echo "[화면 보호기 설정]"
echo "  활성화 시간: $(sudo -u "$CURRENT_USER" defaults -currentHost read com.apple.screensaver idleTime 2>/dev/null || echo '미설정') 초"
echo "  암호 요청: 시스템 설정 > 잠금 화면에서 직접 확인"

echo ""
echo "[자동 로그아웃 설정]"
echo "  자동 로그아웃: $(defaults read /Library/Preferences/.GlobalPreferences com.apple.autologout.AutoLogOutDelay 2>/dev/null || echo '미설정') 초"

echo ""
echo "============================================="
echo "ISMS 화면 잠금 설정 요약"
echo "============================================="
echo "• 화면 보호기 활성화: 10 분"
echo "• 자동 로그아웃: 10 분"
echo "• 자동 로그인: 비활성화"
echo "• 터미널 세션 타임아웃: 10 분"
echo "• SSH 세션 타임아웃: 10 분"
echo ""
echo "⚠️  수동 설정 필요:"
echo "   시스템 설정 > 잠금 화면 > '화면 보호기 시작 후 암호 요구' → '즉시' 선택"
echo ""
echo "✅ ISMS 화면 잠금 설정이 완료되었습니다."
echo ""
echo "💡 즉시 화면 잠금 단축키: Control + Command + Q"
