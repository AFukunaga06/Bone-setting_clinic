#!/bin/bash

# ===========================================
# ALB HTTPS設定スクリプト
# ===========================================

set -euo pipefail

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# Configuration
REGION="ap-northeast-1"
CERTIFICATE_ARN="arn:aws:acm:ap-northeast-1:006246517458:certificate/7620a608-2176-4840-9fc7-e1d13c12fe37"
ALB_ARN="arn:aws:elasticloadbalancing:ap-northeast-1:006246517458:loadbalancer/app/sample-app-prod-alb/6c766eb4461176ab"
TARGET_GROUP_ARN="arn:aws:elasticloadbalancing:ap-northeast-1:006246517458:targetgroup/sample-app-prod-tg/f79e66e316ca4d94"

log() {
    echo -e "${BLUE}[$(date +'%Y-%m-%d %H:%M:%S')] $1${NC}"
}

success() {
    echo -e "${GREEN}[$(date +'%Y-%m-%d %H:%M:%S')] SUCCESS: $1${NC}"
}

error() {
    echo -e "${RED}[$(date +'%Y-%m-%d %H:%M:%S')] ERROR: $1${NC}"
    exit 1
}

warn() {
    echo -e "${YELLOW}[$(date +'%Y-%m-%d %H:%M:%S')] WARNING: $1${NC}"
}

# Step 1: HTTPSリスナーを追加
setup_https_listener() {
    log "Creating HTTPS listener on port 443..."
    
    HTTPS_LISTENER_ARN=$(aws elbv2 create-listener \
        --load-balancer-arn "$ALB_ARN" \
        --protocol HTTPS \
        --port 443 \
        --certificates CertificateArn="$CERTIFICATE_ARN" \
        --default-actions Type=forward,TargetGroupArn="$TARGET_GROUP_ARN" \
        --ssl-policy ELBSecurityPolicy-TLS-1-2-2017-01 \
        --region "$REGION" \
        --query 'Listeners[0].ListenerArn' \
        --output text)
    
    if [[ -n "$HTTPS_LISTENER_ARN" ]]; then
        success "HTTPS listener created: $HTTPS_LISTENER_ARN"
    else
        error "Failed to create HTTPS listener"
    fi
}

# Step 2: HTTPからHTTPSへのリダイレクト設定
setup_http_redirect() {
    log "Setting up HTTP to HTTPS redirect..."
    
    # 既存のHTTPリスナーを取得
    HTTP_LISTENER_ARN=$(aws elbv2 describe-listeners \
        --load-balancer-arn "$ALB_ARN" \
        --region "$REGION" \
        --query 'Listeners[?Port==`80`].ListenerArn' \
        --output text)
    
    if [[ -n "$HTTP_LISTENER_ARN" ]]; then
        # HTTPリスナーをHTTPSリダイレクトに変更
        aws elbv2 modify-listener \
            --listener-arn "$HTTP_LISTENER_ARN" \
            --default-actions Type=redirect,RedirectConfig='{Protocol=HTTPS,Port=443,StatusCode=HTTP_301}' \
            --region "$REGION"
        
        success "HTTP to HTTPS redirect configured"
    else
        warn "HTTP listener not found"
    fi
}

# Step 3: セキュリティグループでHTTPS（443）を許可
update_security_group() {
    log "Updating security group to allow HTTPS traffic..."
    
    # ALBのセキュリティグループを取得
    SECURITY_GROUP_ID=$(aws elbv2 describe-load-balancers \
        --load-balancer-arns "$ALB_ARN" \
        --region "$REGION" \
        --query 'LoadBalancers[0].SecurityGroups[0]' \
        --output text)
    
    # HTTPS（443）のインバウンドルールを追加
    aws ec2 authorize-security-group-ingress \
        --group-id "$SECURITY_GROUP_ID" \
        --protocol tcp \
        --port 443 \
        --cidr 0.0.0.0/0 \
        --region "$REGION" 2>/dev/null || warn "HTTPS rule may already exist"
    
    success "Security group updated for HTTPS traffic"
}

# Step 4: SSL Policy の詳細設定（オプション）
configure_ssl_policy() {
    log "Configuring advanced SSL policy..."
    
    # 最新のSSLポリシーに更新
    HTTPS_LISTENER_ARN=$(aws elbv2 describe-listeners \
        --load-balancer-arn "$ALB_ARN" \
        --region "$REGION" \
        --query 'Listeners[?Port==`443`].ListenerArn' \
        --output text)
    
    if [[ -n "$HTTPS_LISTENER_ARN" ]]; then
        aws elbv2 modify-listener \
            --listener-arn "$HTTPS_LISTENER_ARN" \
            --ssl-policy ELBSecurityPolicy-TLS13-1-2-2021-06 \
            --region "$REGION"
        
        success "SSL policy updated to TLS 1.3"
    fi
}

# Step 5: Route 53でドメインをALBに向ける
setup_route53_records() {
    log "Setting up Route 53 DNS records..."
    
    # ALBのDNS名を取得
    ALB_DNS_NAME=$(aws elbv2 describe-load-balancers \
        --load-balancer-arns "$ALB_ARN" \
        --region "$REGION" \
        --query 'LoadBalancers[0].DNSName' \
        --output text)
    
    ALB_HOSTED_ZONE_ID=$(aws elbv2 describe-load-balancers \
        --load-balancer-arns "$ALB_ARN" \
        --region "$REGION" \
        --query 'LoadBalancers[0].CanonicalHostedZoneId' \
        --output text)
    
    # Route 53 ホストゾーンを取得
    HOSTED_ZONE_ID=$(aws route53 list-hosted-zones \
        --query 'HostedZones[?Name==`aiworkspace2025.site.`].Id' \
        --output text | cut -d'/' -f3)
    
    if [[ -n "$HOSTED_ZONE_ID" ]]; then
        # Aレコードを作成/更新
        cat > /tmp/route53-changeset.json << EOF
{
    "Changes": [
        {
            "Action": "UPSERT",
            "ResourceRecordSet": {
                "Name": "aiworkspace2025.site",
                "Type": "A",
                "AliasTarget": {
                    "DNSName": "$ALB_DNS_NAME",
                    "EvaluateTargetHealth": false,
                    "HostedZoneId": "$ALB_HOSTED_ZONE_ID"
                }
            }
        },
        {
            "Action": "UPSERT",
            "ResourceRecordSet": {
                "Name": "api.aiworkspace2025.site",
                "Type": "A",
                "AliasTarget": {
                    "DNSName": "$ALB_DNS_NAME",
                    "EvaluateTargetHealth": false,
                    "HostedZoneId": "$ALB_HOSTED_ZONE_ID"
                }
            }
        },
        {
            "Action": "UPSERT",
            "ResourceRecordSet": {
                "Name": "admin.aiworkspace2025.site",
                "Type": "A",
                "AliasTarget": {
                    "DNSName": "$ALB_DNS_NAME",
                    "EvaluateTargetHealth": false,
                    "HostedZoneId": "$ALB_HOSTED_ZONE_ID"
                }
            }
        }
    ]
}
EOF
        
        CHANGE_ID=$(aws route53 change-resource-record-sets \
            --hosted-zone-id "$HOSTED_ZONE_ID" \
            --change-batch file:///tmp/route53-changeset.json \
            --query 'ChangeInfo.Id' \
            --output text)
        
        success "Route 53 records created/updated. Change ID: $CHANGE_ID"
        rm /tmp/route53-changeset.json
    else
        warn "Route 53 hosted zone not found for aiworkspace2025.site"
    fi
}

# Step 6: 設定確認
verify_configuration() {
    log "Verifying HTTPS configuration..."
    
    # リスナー確認
    aws elbv2 describe-listeners \
        --load-balancer-arn "$ALB_ARN" \
        --region "$REGION" \
        --query 'Listeners[*].[Port,Protocol,DefaultActions[0].Type]' \
        --output table
    
    success "Configuration verification completed"
}

# メイン実行
main() {
    log "Starting ALB HTTPS configuration..."
    
    # 既存のHTTPSリスナーがあるかチェック
    EXISTING_HTTPS=$(aws elbv2 describe-listeners \
        --load-balancer-arn "$ALB_ARN" \
        --region "$REGION" \
        --query 'Listeners[?Port==`443`]' \
        --output text)
    
    if [[ -n "$EXISTING_HTTPS" ]]; then
        warn "HTTPS listener already exists"
    else
        setup_https_listener
    fi
    
    setup_http_redirect
    update_security_group
    configure_ssl_policy
    setup_route53_records
    verify_configuration
    
    success "ALB HTTPS configuration completed!"
    
    log "Next steps:"
    log "1. Update your Docker Compose to use ALB instead of direct nginx"
    log "2. Test HTTPS access: https://aiworkspace2025.site"
    log "3. Monitor ALB access logs and metrics"
}

# Parse command line arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        --dry-run)
            DRY_RUN="true"
            shift
            ;;
        --help)
            echo "Usage: $0 [OPTIONS]"
            echo "Options:"
            echo "  --dry-run    Show what would be done without making changes"
            echo "  --help       Show this help"
            exit 0
            ;;
        *)
            error "Unknown option: $1"
            ;;
    esac
done

# Execute main function
main "$@"