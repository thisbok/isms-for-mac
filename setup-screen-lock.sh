#!/bin/bash

# =============================================================================
# macOS ISMS 화면 잠금 설정 스크립트
# =============================================================================
# ISMS 인증 기준에 맞는 화면 보호기 정책을 설정합니다.
# (자동 로그아웃은 비활성화 - 화면 잠금만 사용)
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
echo "macOS ISMS 화면 잠금 설정"
echo "============================================="
echo "대상 사용자: $CURRENT_USER"
echo ""

# -----------------------------------------------------------------------------
# PC 유형 선택
# -----------------------------------------------------------------------------
echo "=== PC 유형 선택 ==="
echo ""
echo "1) 개인 PC - 화면 잠금만 적용 (자동 로그아웃 없음)"
echo "2) 공용 PC - 화면 잠금 + 자동 로그아웃 적용"
echo ""
read -p "PC 유형을 선택하세요 (1 또는 2) [기본값: 1]: " PC_TYPE

# 기본값 처리
if [[ -z "$PC_TYPE" ]]; then
    PC_TYPE=1
fi

if [[ "$PC_TYPE" == "1" ]]; then
    ENABLE_AUTO_LOGOUT=false
    echo "✓ 개인 PC 모드: 화면 잠금만 사용"
elif [[ "$PC_TYPE" == "2" ]]; then
    ENABLE_AUTO_LOGOUT=true
    echo "✓ 공용 PC 모드: 화면 잠금 + 자동 로그아웃"
else
    echo "❌ 잘못된 선택입니다. 1 또는 2를 입력하세요."
    exit 1
fi

# -----------------------------------------------------------------------------
# 설정값 정의 (ISMS 기준)
# -----------------------------------------------------------------------------
SCREENSAVER_IDLE_TIME=600      # 화면 보호기 활성화: 10 분 (초)
AUTO_LOGOUT_TIME=600            # 자동 로그아웃: 10 분 (초, 공용 PC인 경우)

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
# 2. 자동 로그아웃 설정 (PC 유형에 따라)
# -----------------------------------------------------------------------------
echo ""
echo "[2/3] 자동 로그아웃 설정 중..."

if [[ "$ENABLE_AUTO_LOGOUT" == true ]]; then
    # 공용 PC: 자동 로그아웃 활성화
    LOGOUT_RESULT=$(defaults write /Library/Preferences/.GlobalPreferences com.apple.autologout.AutoLogOutDelay -int $AUTO_LOGOUT_TIME 2>&1)
    if [[ $? -eq 0 ]]; then
        echo "✅ 자동 로그아웃 활성화: $((AUTO_LOGOUT_TIME/60)) 분 (공용 PC)"
    else
        echo "❌ 자동 로그아웃 설정 실패: $LOGOUT_RESULT"
    fi
else
    # 개인 PC: 자동 로그아웃 비활성화
    # 먼저 설정이 존재하는지 확인
    CURRENT_LOGOUT=$(defaults read /Library/Preferences/.GlobalPreferences com.apple.autologout.AutoLogOutDelay 2>/dev/null || echo "")
    if [[ -n "$CURRENT_LOGOUT" ]]; then
        # 설정이 존재하면 제거
        LOGOUT_RESULT=$(defaults delete /Library/Preferences/.GlobalPreferences com.apple.autologout.AutoLogOutDelay 2>&1)
        if [[ $? -eq 0 ]]; then
            echo "✅ 자동 로그아웃 비활성화 (개인 PC - 화면 잠금만 사용)"
        else
            echo "⚠️  자동 로그아웃 설정 제거 실패: $LOGOUT_RESULT"
        fi
    else
        # 이미 설정이 없는 경우
        echo "✅ 자동 로그아웃이 이미 비활성화되어 있음 (개인 PC)"
    fi
fi

# -----------------------------------------------------------------------------
# 3. SSH 세션 타임아웃 설정 (선택사항)
# -----------------------------------------------------------------------------
echo ""
echo "[3/3] SSH 세션 타임아웃 설정..."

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
LOGOUT_VAL=$(defaults read /Library/Preferences/.GlobalPreferences com.apple.autologout.AutoLogOutDelay 2>/dev/null || echo '비활성화')
if [[ "$LOGOUT_VAL" == "비활성화" ]]; then
    echo "  자동 로그아웃: 비활성화 (개인 PC - 화면 잠금만 사용)"
else
    echo "  자동 로그아웃: $LOGOUT_VAL 초 (공용 PC)"
fi

echo ""
echo "============================================="
echo "ISMS 화면 잠금 설정 요약"
echo "============================================="
if [[ "$ENABLE_AUTO_LOGOUT" == true ]]; then
    echo "• PC 유형: 공용 PC"
    echo "• 화면 보호기 활성화: 10 분"
    echo "• 자동 로그아웃: 10 분"
else
    echo "• PC 유형: 개인 PC"
    echo "• 화면 보호기 활성화: 10 분"
    echo "• 자동 로그아웃: 비활성화 (화면 잠금만 사용)"
fi
echo "• SSH 세션 타임아웃: 10 분 (SSH 활성화 시)"
echo ""
echo "⚠️  수동 설정 필요:"
echo "   시스템 설정 > 잠금 화면 > '화면 보호기 시작 후 암호 요구' → '즉시' 선택"
echo ""
echo "✅ ISMS 화면 잠금 설정이 완료되었습니다."
echo ""
echo "💡 즉시 화면 잠금 단축키: Control + Command + Q"
