#!/bin/bash

# =============================================================================
# macOS 패스워드 정책 설정 스크립트 (완화 버전 / 경량)
# =============================================================================
# ISMS 기준을 완화한 경량 패스워드 정책을 설정합니다.
# 실사용 편의를 우선하여 복잡도/만료 요건을 낮춘 버전입니다.
# 실행 방법: sudo ./setup-password-policy-relaxed.sh
#
# 원본(엄격): setup-password-policy.sh
# 완화 내역:
#   • 최소 길이: 9 자 → 8 자
#   • 복잡도: 대문자/소문자/특수문자 필수 → 해제 (영문 + 숫자만 필수)
#   • 최대 사용 기간: 90 일 → 없음 (만료 미적용)
#   • 최소 사용 기간: 1 일 → 없음
#   • 패스워드 이력: 12 개 → 없음 (미적용)
#   • 계정 잠금: 5 회 / 30 분 → 5 회 / 15 분 (유지)
# =============================================================================

# set -e 제거: 개별 설정 실패 시에도 나머지 설정 계속 진행

# Root 권한 확인
if [[ $EUID -ne 0 ]]; then
   echo "❌ 이 스크립트는 root 권한으로 실행해야 합니다."
   echo "   사용법: sudo $0"
   exit 1
fi

echo "============================================="
echo "macOS 패스워드 정책 설정 (완화 버전)"
echo "============================================="

# -----------------------------------------------------------------------------
# 1. 글로벌 패스워드 정책 설정
# -----------------------------------------------------------------------------
echo ""
echo "[1/3] 글로벌 패스워드 정책 설정 중..."

# 완화 기준 패스워드 정책
# - 최소 길이: 8 자 이상
# - 복잡도: 영문 + 숫자 조합 (특수문자/대소문자 혼합은 미적용)
# - 최대 사용 기간: 없음 (만료 미적용)
# - 패스워드 이력: 없음 (미적용)
# - 계정 잠금: 5 회 실패 시 잠금
# - 잠금 해제 시간: 15 분

# -setglobalpolicy 는 기존 키에 병합되므로, 엄격 버전이 남긴 키
# (requiresMixedCase, requiresSymbol, usingHistory, maxMinutesUntilChangePassword)
# 를 먼저 지워야 완화가 실제로 적용된다.
pwpolicy -clearaccountpolicies

pwpolicy -setglobalpolicy \
"minChars=8 \
requiresAlpha=1 \
requiresNumeric=1 \
maxFailedLoginAttempts=5 \
minutesUntilFailedLoginReset=15"

echo "✅ 글로벌 패스워드 정책이 설정되었습니다."

# -----------------------------------------------------------------------------
# 2. 현재 사용자에 대한 계정 정책 설정 (XML 형식)
# -----------------------------------------------------------------------------
echo ""
echo "[2/3] 계정 정책 파일 생성 중..."

POLICY_FILE="/tmp/relaxed_password_policy.plist"

cat > "$POLICY_FILE" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>policyCategoryPasswordContent</key>
    <array>
        <dict>
            <key>policyContent</key>
            <string>policyAttributePassword matches '.{8,}'</string>
            <key>policyIdentifier</key>
            <string>Relaxed - Minimum Length</string>
            <key>policyParameters</key>
            <dict>
                <key>minimumLength</key>
                <integer>8</integer>
            </dict>
        </dict>
        <dict>
            <key>policyContent</key>
            <string>policyAttributePassword matches '.*[A-Za-z].*'</string>
            <key>policyIdentifier</key>
            <string>Relaxed - Require Letter</string>
        </dict>
        <dict>
            <key>policyContent</key>
            <string>policyAttributePassword matches '.*[0-9].*'</string>
            <key>policyIdentifier</key>
            <string>Relaxed - Require Number</string>
        </dict>
    </array>
    <key>policyCategoryAuthentication</key>
    <array>
        <dict>
            <key>policyContent</key>
            <string>policyAttributeFailedAuthentications &lt; policyAttributeMaximumFailedAuthentications</string>
            <key>policyIdentifier</key>
            <string>Relaxed - Account Lockout</string>
            <key>policyParameters</key>
            <dict>
                <key>policyAttributeMaximumFailedAuthentications</key>
                <integer>5</integer>
                <key>autoEnableInSeconds</key>
                <integer>900</integer>
            </dict>
        </dict>
    </array>
</dict>
</plist>
EOF

echo "✅ 계정 정책 파일이 생성되었습니다: $POLICY_FILE"

# -----------------------------------------------------------------------------
# 3. 사용자 계정에 정책 적용
# -----------------------------------------------------------------------------
echo ""
echo "[3/3] 사용자 계정에 정책 적용 중..."

# 현재 로그인된 사용자 확인
CURRENT_USER=$(stat -f "%Su" /dev/console)

if [ -n "$CURRENT_USER" ] && [ "$CURRENT_USER" != "root" ]; then
    pwpolicy -u "$CURRENT_USER" -setaccountpolicies "$POLICY_FILE"
    echo "✅ 사용자 '$CURRENT_USER'에게 정책이 적용되었습니다."
else
    echo "⚠️  현재 사용자를 확인할 수 없습니다. 수동으로 적용하세요:"
    echo "   sudo pwpolicy -u <사용자명> -setaccountpolicies $POLICY_FILE"
fi

# -----------------------------------------------------------------------------
# 정책 확인
# -----------------------------------------------------------------------------
echo ""
echo "============================================="
echo "설정된 정책 확인"
echo "============================================="

echo ""
echo "[글로벌 정책]"
pwpolicy -getglobalpolicy

echo ""
echo "[계정 정책 - $CURRENT_USER]"
pwpolicy -u "$CURRENT_USER" -getaccountpolicies 2>/dev/null || echo "계정 정책을 확인할 수 없습니다."

echo ""
echo "============================================="
echo "완화 패스워드 정책 설정 요약"
echo "============================================="
echo "• 최소 패스워드 길이: 8 자"
echo "• 영문 필수: 예 (대소문자 구분 없음)"
echo "• 숫자 필수: 예"
echo "• 특수문자 필수: 아니오 (미적용)"
echo "• 대소문자 혼합 필수: 아니오 (미적용)"
echo "• 패스워드 최대 사용 기간: 없음 (만료 미적용)"
echo "• 로그인 실패 시 잠금: 5 회"
echo "• 잠금 해제 대기 시간: 15 분"
echo "• 패스워드 이력 관리: 없음 (미적용)"
echo "============================================="
echo ""
echo "⚠️  주의: 본 정책은 ISMS 엄격 기준을 완화한 버전입니다."
echo "    ISMS 인증 심사 대응이 필요하면 setup-password-policy.sh 를 사용하세요."
echo ""
echo "✅ 완화 패스워드 정책 설정이 완료되었습니다."

# 임시 파일 정리
rm -f "$POLICY_FILE"
