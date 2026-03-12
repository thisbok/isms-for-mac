#!/bin/bash

# =============================================================================
# macOS ISMS 보안 상태 점검 스크립트
# =============================================================================
# ISMS 인증 심사 기준에 따른 보안 설정 상태를 점검합니다.
# 실행 방법: sudo ./check-security-status.sh
# =============================================================================

# set -e 제거: 개별 점검 실패 시에도 나머지 점검 계속 진행

# 색상 정의
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# 점검 결과 카운터
PASS_COUNT=0
FAIL_COUNT=0
WARN_COUNT=0

# 결과 출력 함수
print_pass() {
    echo -e "${GREEN}[PASS]${NC} $1"
    ((PASS_COUNT++))
}

print_fail() {
    echo -e "${RED}[FAIL]${NC} $1"
    ((FAIL_COUNT++))
}

print_warn() {
    echo -e "${YELLOW}[WARN]${NC} $1"
    ((WARN_COUNT++))
}

print_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

print_header() {
    echo ""
    echo "============================================="
    echo "$1"
    echo "============================================="
}

# Root 권한 확인
check_root() {
    if [[ $EUID -ne 0 ]]; then
        echo -e "${RED}경고: 일부 점검 항목은 root 권한이 필요합니다.${NC}"
        echo "전체 점검을 위해 sudo 로 실행하세요: sudo $0"
        echo ""
    fi
}

# =============================================================================
# 1. 패스워드 정책 점검
# =============================================================================
check_password_policy() {
    print_header "1. 패스워드 정책 점검"

    # 글로벌 정책 확인
    if [[ $EUID -eq 0 ]]; then
        POLICY=$(pwpolicy -getglobalpolicy 2>/dev/null || echo "")

        if [[ -n "$POLICY" ]]; then
            print_pass "글로벌 패스워드 정책이 설정되어 있습니다"

            # 최소 길이 확인
            if echo "$POLICY" | grep -q "minChars"; then
                MIN_CHARS=$(echo "$POLICY" | grep -o 'minChars=[0-9]*' | cut -d= -f2)
                if [[ "$MIN_CHARS" -ge 8 ]]; then
                    print_pass "최소 패스워드 길이: ${MIN_CHARS}자"
                else
                    print_fail "최소 패스워드 길이 부족: ${MIN_CHARS}자 (권장: 8 자 이상)"
                fi
            else
                print_warn "최소 패스워드 길이가 설정되지 않았습니다"
            fi

            # 복잡도 확인
            if echo "$POLICY" | grep -q "requiresAlpha=1"; then
                print_pass "영문자 필수 요구 활성화"
            else
                print_fail "영문자 필수 요구 비활성화"
            fi

            if echo "$POLICY" | grep -q "requiresNumeric=1"; then
                print_pass "숫자 필수 요구 활성화"
            else
                print_fail "숫자 필수 요구 비활성화"
            fi

            if echo "$POLICY" | grep -q "requiresSymbol=1"; then
                print_pass "특수문자 필수 요구 활성화"
            else
                print_warn "특수문자 필수 요구 비활성화"
            fi

            # 계정 잠금 확인
            if echo "$POLICY" | grep -q "maxFailedLoginAttempts"; then
                MAX_FAIL=$(echo "$POLICY" | grep -o 'maxFailedLoginAttempts=[0-9]*' | cut -d= -f2)
                print_pass "계정 잠금 설정: ${MAX_FAIL}회 실패 시"
            else
                print_fail "계정 잠금 정책이 설정되지 않았습니다"
            fi
        else
            print_fail "글로벌 패스워드 정책이 설정되지 않았습니다"
        fi

        # 현재 사용자 계정 정책도 별도로 확인 (글로벌 정책 유무와 무관하게)
        CURRENT_USER=$(stat -f "%Su" /dev/console 2>/dev/null || echo "$SUDO_USER")
        if [[ -n "$CURRENT_USER" && "$CURRENT_USER" != "root" ]]; then
            ACCOUNT_POLICY=$(pwpolicy -u "$CURRENT_USER" -getaccountpolicies 2>/dev/null || echo "")
            # 실제 정책 내용이 있는지 확인 (빈 plist 나 "No account policies" 제외)
            if [[ -n "$ACCOUNT_POLICY" ]] && \
               ! echo "$ACCOUNT_POLICY" | grep -qi "no account policies" && \
               echo "$ACCOUNT_POLICY" | grep -q "<dict>"; then
                print_pass "사용자 '$CURRENT_USER' 계정 정책이 설정되어 있습니다"
            else
                print_warn "사용자 '$CURRENT_USER' 계정 정책이 설정되지 않았습니다"
            fi
        fi
    else
        print_warn "패스워드 정책 확인을 위해 root 권한이 필요합니다"
    fi
}

# =============================================================================
# 2. 화면 보호기/잠금 설정 점검
# =============================================================================
check_screensaver() {
    print_header "2. 화면 보호기/잠금 설정 점검"

    # 콘솔 사용자 확인 (sudo 로 실행해도 실제 사용자 확인)
    CURRENT_USER=$(stat -f "%Su" /dev/console)

    # 화면 보호기 시간 확인 (macOS 26: ByHost 위치에 저장)
    IDLE_TIME=$(sudo -u "$CURRENT_USER" defaults -currentHost read com.apple.screensaver idleTime 2>/dev/null) || \
    IDLE_TIME=""

    if [[ -n "$IDLE_TIME" && "$IDLE_TIME" -gt 0 && "$IDLE_TIME" -le 900 ]]; then
        print_pass "화면 보호기 활성화 시간: $((IDLE_TIME/60)) 분"
    elif [[ -n "$IDLE_TIME" && "$IDLE_TIME" -gt 900 ]]; then
        print_warn "화면 보호기 활성화 시간이 15 분을 초과합니다: $((IDLE_TIME/60)) 분"
    else
        print_fail "화면 보호기가 비활성화되어 있습니다"
    fi

    # macOS 26: sysadminctl 로 암호 요청 설정 확인
    SCREENLOCK_STATUS=$(sysadminctl -screenLock status 2>&1)
    if echo "$SCREENLOCK_STATUS" | grep -qi "immediate"; then
        print_pass "화면 잠금 암호 요청: 즉시"
    elif echo "$SCREENLOCK_STATUS" | grep -qi "seconds"; then
        DELAY_SECONDS=$(echo "$SCREENLOCK_STATUS" | grep -o '[0-9]*' | tail -1)
        if [[ -n "$DELAY_SECONDS" && "$DELAY_SECONDS" -le 5 ]]; then
            print_pass "화면 잠금 암호 요청: ${DELAY_SECONDS}초"
        else
            print_warn "화면 잠금 암호 요청: ${DELAY_SECONDS}초 (권장: 즉시 또는 5 초 이내)"
            echo "         → 시스템 설정 > 잠금 화면 > '화면 보호기 시작 후 암호 요구' → '즉시'"
        fi
    else
        print_info "암호 요청 설정 확인 불가: $SCREENLOCK_STATUS"
    fi
}

# =============================================================================
# 3. 방화벽 설정 점검
# =============================================================================
check_firewall() {
    print_header "3. 방화벽 설정 점검"

    if [[ $EUID -eq 0 ]]; then
        # 방화벽 상태 확인 (macOS 26: "Firewall is enabled" 형식)
        FW_OUTPUT=$(/usr/libexec/ApplicationFirewall/socketfilterfw --getglobalstate 2>/dev/null)
        if echo "$FW_OUTPUT" | grep -qi "enabled\| on"; then
            print_pass "방화벽 활성화됨"
        else
            print_fail "방화벽 비활성화됨"
        fi

        # 스텔스 모드 확인 (macOS 26: "Firewall stealth mode is on" 형식)
        STEALTH_OUTPUT=$(/usr/libexec/ApplicationFirewall/socketfilterfw --getstealthmode 2>/dev/null)
        if echo "$STEALTH_OUTPUT" | grep -qi "enabled\| on"; then
            print_pass "스텔스 모드 활성화됨"
        else
            print_warn "스텔스 모드 비활성화됨"
        fi

        # 로깅 확인 (macOS 26 에서 기본 활성화)
        print_info "방화벽 로깅: macOS 26 에서 기본 활성화됨"
    else
        print_warn "방화벽 상태 확인을 위해 root 권한이 필요합니다"
    fi
}

# =============================================================================
# 4. FileVault 디스크 암호화 점검
# =============================================================================
check_filevault() {
    print_header "4. FileVault 디스크 암호화 점검"

    if [[ $EUID -eq 0 ]]; then
        FV_STATUS=$(fdesetup status 2>/dev/null)
        if echo "$FV_STATUS" | grep -q "FileVault is On"; then
            print_pass "FileVault 활성화됨"
        elif echo "$FV_STATUS" | grep -q "Encryption in progress"; then
            print_warn "FileVault 암호화 진행 중"
        else
            print_fail "FileVault 비활성화됨 - 전체 디스크 암호화 필요"
        fi
    else
        # 일반 사용자로도 확인 가능한 방법
        if diskutil info / 2>/dev/null | grep -q "FileVault: Yes"; then
            print_pass "FileVault 활성화됨"
        else
            print_warn "FileVault 상태 확인을 위해 root 권한 권장"
        fi
    fi
}

# =============================================================================
# 5. 원격 접속 설정 점검
# =============================================================================
check_remote_access() {
    print_header "5. 원격 접속 설정 점검"

    # SSH 상태 확인
    if [[ $EUID -eq 0 ]]; then
        SSH_STATUS=$(systemsetup -getremotelogin 2>/dev/null | grep -io "On\|Off")
        if [[ "$SSH_STATUS" == "Off" ]]; then
            print_pass "SSH (원격 로그인) 비활성화됨"
        else
            print_warn "SSH (원격 로그인) 활성화됨"
            echo "         → 비활성화: 시스템 설정 > 일반 > 공유 > 원격 로그인 끄기"
        fi
    else
        # root 아닌 경우 launchctl 로 확인
        if launchctl list 2>/dev/null | grep -q "com.openssh.sshd"; then
            print_warn "SSH (원격 로그인) 활성화됨"
            echo "         → 비활성화: 시스템 설정 > 일반 > 공유 > 원격 로그인 끄기"
        else
            print_pass "SSH (원격 로그인) 비활성화됨"
        fi
    fi

    # 화면 공유 확인
    if launchctl list 2>/dev/null | grep -q "com.apple.screensharing"; then
        print_warn "화면 공유가 활성화됨"
    else
        print_pass "화면 공유 비활성화됨"
    fi

    # Remote Management 확인
    if launchctl list 2>/dev/null | grep -q "com.apple.RemoteManagement"; then
        print_warn "원격 관리 활성화됨"
    else
        print_pass "원격 관리 비활성화됨"
    fi
}

# =============================================================================
# 6. 감사 로그 설정 점검
# =============================================================================
check_audit() {
    print_header "6. 감사 로그 설정 점검"

    # 감사 로그 디렉토리 및 current 심볼릭 링크 확인
    if [[ -d "/var/audit" && -L "/var/audit/current" ]]; then
        print_pass "감사 로그 활성화됨"
        LOG_COUNT=$(ls -1 /var/audit 2>/dev/null | wc -l)
        print_info "감사 로그 파일 수: $LOG_COUNT"
    elif [[ -d "/var/audit" ]]; then
        print_warn "감사 로그 디렉토리 존재하나 current 링크 없음"
    else
        print_fail "감사 로그 디렉토리가 없습니다"
    fi
}

# =============================================================================
# 7. 자동 로그아웃 점검 (PC 유형에 따라)
# =============================================================================
check_auto_logout() {
    print_header "7. 자동 로그아웃 설정 점검"

    AUTO_LOGOUT=$(defaults read /Library/Preferences/.GlobalPreferences com.apple.autologout.AutoLogOutDelay 2>/dev/null || echo "0")

    if [[ "$AUTO_LOGOUT" -gt 0 && "$AUTO_LOGOUT" -le 600 ]]; then
        print_pass "자동 로그아웃 설정: $((AUTO_LOGOUT/60)) 분 (공용 PC)"
    elif [[ "$AUTO_LOGOUT" -gt 600 ]]; then
        print_warn "자동 로그아웃 시간이 10 분을 초과: $((AUTO_LOGOUT/60)) 분"
    else
        print_info "자동 로그아웃 비활성화 (개인 PC - 화면 잠금만 사용)"
        print_info "→ 공용 PC인 경우: 자동 로그아웃 10분 설정 권장"
    fi
}

# =============================================================================
# 8. 소프트웨어 업데이트 점검
# =============================================================================
check_software_update() {
    print_header "8. 소프트웨어 업데이트 설정 점검"

    # macOS 26 에서는 CLI 로 확인 불가
    print_info "자동 업데이트 설정은 GUI 에서 확인 필요"
    echo "         → 시스템 설정 > 일반 > 소프트웨어 업데이트"
}

# =============================================================================
# 9. Gatekeeper 점검
# =============================================================================
check_gatekeeper() {
    print_header "9. Gatekeeper 설정 점검"

    GK_STATUS=$(spctl --status 2>/dev/null)
    if echo "$GK_STATUS" | grep -q "enabled"; then
        print_pass "Gatekeeper 활성화됨"
    else
        print_fail "Gatekeeper 비활성화됨 - 보안 위험"
    fi
}

# =============================================================================
# 10. SIP (System Integrity Protection) 점검
# =============================================================================
check_sip() {
    print_header "10. SIP (System Integrity Protection) 점검"

    SIP_STATUS=$(csrutil status 2>/dev/null)
    if echo "$SIP_STATUS" | grep -q "enabled"; then
        print_pass "SIP 활성화됨"
    else
        print_fail "SIP 비활성화됨 - 즉시 활성화 필요"
    fi
}

# =============================================================================
# 11. 추가 보안 점검
# =============================================================================
check_additional() {
    print_header "11. 추가 보안 설정 점검"

    # 자동 로그인 확인
    AUTO_LOGIN=$(defaults read /Library/Preferences/com.apple.loginwindow autoLoginUser 2>/dev/null || echo "")
    if [[ -z "$AUTO_LOGIN" ]]; then
        print_pass "자동 로그인 비활성화됨"
    else
        print_fail "자동 로그인 활성화됨 - 비활성화 필요"
    fi

    # 게스트 계정 확인
    GUEST=$(defaults read /Library/Preferences/com.apple.loginwindow GuestEnabled 2>/dev/null || echo "0")
    if [[ "$GUEST" -eq 0 ]]; then
        print_pass "게스트 계정 비활성화됨"
    else
        print_warn "게스트 계정 활성화됨"
    fi

    # Bluetooth 상태 확인
    BT_STATUS=$(defaults read /Library/Preferences/com.apple.Bluetooth ControllerPowerState 2>/dev/null || echo "1")
    if [[ "$BT_STATUS" -eq 0 ]]; then
        print_pass "Bluetooth 비활성화됨"
    else
        print_info "Bluetooth 활성화됨 (필요시만 사용 권장)"
    fi

    # AirDrop 상태 확인
    AIRDROP=$(defaults read com.apple.NetworkBrowser DisableAirDrop 2>/dev/null || echo "0")
    if [[ "$AIRDROP" -eq 1 ]]; then
        print_pass "AirDrop 비활성화됨"
    else
        print_info "AirDrop 활성화됨 (필요시만 사용 권장)"
    fi
}

# =============================================================================
# 결과 요약
# =============================================================================
print_summary() {
    print_header "점검 결과 요약"

    TOTAL=$((PASS_COUNT + FAIL_COUNT + WARN_COUNT))

    echo ""
    echo -e "총 점검 항목: ${TOTAL}개"
    echo -e "${GREEN}통과: ${PASS_COUNT}개${NC}"
    echo -e "${RED}실패: ${FAIL_COUNT}개${NC}"
    echo -e "${YELLOW}경고: ${WARN_COUNT}개${NC}"
    echo ""

    if [[ $FAIL_COUNT -eq 0 ]]; then
        echo -e "${GREEN}✅ ISMS 기준 필수 항목을 모두 충족합니다.${NC}"
    else
        echo -e "${RED}⚠️  ISMS 기준 미충족 항목이 있습니다. 조치가 필요합니다.${NC}"
    fi

    if [[ $WARN_COUNT -gt 0 ]]; then
        echo -e "${YELLOW}💡 경고 항목에 대한 검토를 권장합니다.${NC}"
    fi

    echo ""
    echo "============================================="
    echo "점검 완료: $(date '+%Y-%m-%d %H:%M:%S')"
    echo "============================================="
}

# =============================================================================
# 메인 실행
# =============================================================================
main() {
    echo "============================================="
    echo "macOS ISMS 보안 상태 점검"
    echo "============================================="
    echo "점검 시작: $(date '+%Y-%m-%d %H:%M:%S')"
    echo "macOS 버전: $(sw_vers -productVersion)"
    echo "호스트명: $(hostname)"

    check_root

    check_password_policy
    check_screensaver
    check_firewall
    check_filevault
    check_remote_access
    check_audit
    check_auto_logout
    check_software_update
    check_gatekeeper
    check_sip
    check_additional

    print_summary
}

main "$@"
